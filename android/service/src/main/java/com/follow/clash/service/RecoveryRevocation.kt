package com.follow.clash.service

import com.follow.clash.common.GlobalState
import com.follow.clash.common.Phase4Mark
import com.follow.clash.service.models.ServiceErrorCode
import com.follow.clash.service.models.ServiceOperationResult
import com.follow.clash.service.models.SessionSnapshot
import com.follow.clash.service.models.SessionState
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference
import java.util.concurrent.locks.ReentrantLock

// One gate for all store instances in :remote. Never wait for a writer to
// invalidate a session. Only the next explicit Start may reopen the gate.
internal class RecoveryAccess {
    class Generation(val blocked: Boolean, @Volatile var readable: Boolean)

    private val generation = AtomicReference(Generation(blocked = false, readable = true))
    val current: Generation get() = generation.get()
    private val storageLock = ReentrantLock()

    // Never queue a new Start / sticky read indefinitely behind a stalled
    // erase. The IO worker itself must still serialize with in-flight saves.
    inline fun <T> withStorage(owner: Generation, unavailable: T, block: () -> T): T {
        if (owner !== current) return unavailable
        try {
            if (!storageLock.tryLock(250L, TimeUnit.MILLISECONDS)) return unavailable
        } catch (_: InterruptedException) {
            Thread.currentThread().interrupt()
            return unavailable
        }
        try {
            return if (owner === current) block() else unavailable
        } finally {
            storageLock.unlock()
        }
    }

    fun invalidate() = Generation(blocked = true, readable = false).also(generation::set)

    fun acceptStart(expected: Generation): Boolean {
        if (!expected.blocked) return current === expected
        // Do not expose the previous record even if this start fails.
        return generation.compareAndSet(expected, Generation(blocked = false, readable = false))
    }

    fun clearIfCurrent(owner: Generation, clear: () -> Boolean): Boolean? {
        if (owner !== current) return null
        storageLock.lock()
        try {
            return if (owner !== current) null else runCatching(clear).getOrDefault(false)
        } finally {
            storageLock.unlock()
        }
    }
}

private const val PENDING_MESSAGE = "VPN recovery checkpoint removal is unconfirmed"

internal fun ServiceOperationResult.withRevocation(confirmed: Boolean): ServiceOperationResult =
    if (confirmed || !success) this else copy(
        errorCode = ServiceErrorCode.RECOVERY_REVOCATION_PENDING,
        message = PENDING_MESSAGE,
    )

internal fun SessionSnapshot.withRevocation(confirmed: Boolean): SessionSnapshot =
    when {
        confirmed || state != SessionState.STOPPED -> this
        lastErrorCode == ServiceErrorCode.VPN_REVOKED ->
            copy(lastErrorMessage = "$lastErrorMessage. $PENDING_MESSAGE")
        else -> SessionSnapshot.stopped(ServiceErrorCode.RECOVERY_REVOCATION_PENDING, PENDING_MESSAGE)
    }

internal class RecoveryRevocation(
    private val access: RecoveryAccess,
    private val clear: () -> Boolean,
    private val report: (Int, Boolean) -> Unit,
    private val scope: CoroutineScope,
    private val lifecycle: Mutex,
    private val confirmationTimeoutMillis: Long = 250L,
    private val wait: suspend (Long) -> Unit = { delay(it) },
    private val owner: RecoveryAccess.Generation = access.invalidate(),
    private val onPending: () -> Unit = { Phase4Mark.emit("vpn_recovery_revocation_pending") },
) {
    val isCurrent get() = access.current === owner

    // Start the first erase immediately, in parallel with physical shutdown.
    private val first = scope.async(Dispatchers.IO) { attempt(1) }

    private fun attempt(number: Int): Boolean? =
        access.clearIfCurrent(owner, clear)?.also { report(number, it) }

    // Caller holds the lifecycle lock and has already stopped the TUN. A save
    // that was in progress when stop arrived cannot outlive this second erase.
    suspend fun finishLocked(onConfirmed: () -> Unit): Boolean {
        val second = scope.async(Dispatchers.IO) {
            first.await()
            attempt(2)
        }
        // A blocked commit cannot be interrupted safely. Only time out the
        // wait, never cancel the serialized erase or publish a false success.
        if (withTimeoutOrNull(confirmationTimeoutMillis) { second.await() } == true) {
            return isCurrent
        }
        // This is not a physical stop failure. A later erase can still succeed.
        if (isCurrent) runCatching { onPending() }
        scope.launch {
            var cleared = second.await() ?: return@launch
            for ((index, millis) in listOf(250L, 1_000L, 3_000L).withIndex()) {
                if (cleared || !isCurrent) break
                wait(millis)
                cleared = withContext(Dispatchers.IO) { attempt(index + 3) } ?: return@launch
            }
            if (cleared) lifecycle.withLock {
                if (isCurrent) onConfirmed()
            }
        }
        return false
    }
}

// Synchronous Binder admission and asynchronous completion belong together.
// Even if the worker never gets scheduled before the next sticky intent,
// neither a newly read grant nor a read made before admission may run.
internal fun dispatchDormantStop(
    lifecycle: ServiceLifecycle,
    scope: CoroutineScope,
    runLock: Mutex,
    store: VpnRecoveryStore,
    ownsService: () -> Boolean,
    snapshot: () -> SessionSnapshot,
    publish: (SessionSnapshot) -> Unit,
    cancelRecovery: () -> Unit,
    begin: (RecoveryAccess.Generation) -> RecoveryRevocation,
    reply: (ServiceOperationResult) -> Unit,
) {
    fun stale() = ServiceOperationResult.failure(ServiceErrorCode.INTERNAL_ERROR, "Stale stop")
    val request = synchronized(lifecycle) {
        val current = snapshot()
        if (!ownsService() || current.state != SessionState.STOPPED || current.sessionId != 0L) {
            return@synchronized null
        }
        lifecycle.reserveDormantStop().also { cancelRecovery() }
    } ?: return reply(stale())
    scope.launch {
        val result = try {
            runLock.withLock {
                val stopped = snapshot()
                if (!lifecycle.owns(request) || stopped.state != SessionState.STOPPED || stopped.sessionId != 0L) {
                    return@withLock stale()
                }
                if (stopped.lastErrorCode != ServiceErrorCode.RECOVERY_REVOCATION_PENDING &&
                    store.definitelyEmpty(request.owner)) {
                    return@withLock if (lifecycle.finishEmptyStop(request)) ServiceOperationResult.success()
                        else stale()
                }
                if (!lifecycle.owns(request)) return@withLock stale()
                finishDormantStopLocked(stopped, snapshot, publish, begin(request.owner))
            }
        } finally {
            request.done.complete(Unit)
        }
        reply(result)
    }
}

private suspend fun finishDormantStopLocked(
    stopped: SessionSnapshot,
    snapshot: () -> SessionSnapshot,
    publish: (SessionSnapshot) -> Unit,
    revocation: RecoveryRevocation,
): ServiceOperationResult {
    val clean = if (stopped.lastErrorCode == ServiceErrorCode.RECOVERY_REVOCATION_PENDING) {
        SessionSnapshot.stopped()
    } else stopped
    val pending = clean.withRevocation(false)
    val confirmed = revocation.finishLocked {
        if (snapshot() === pending) publish(clean)
    }
    if (!revocation.isCurrent || snapshot() !== stopped) {
        return ServiceOperationResult.failure(ServiceErrorCode.INTERNAL_ERROR, "Superseded stop")
    }
    publish(if (confirmed) clean else pending)
    return ServiceOperationResult.success().withRevocation(confirmed)
}

internal fun VpnRecoveryStore.beginRevocation(
    reason: String,
    sessionId: Long,
    owner: RecoveryAccess.Generation = VpnRecoveryStore.access.invalidate(),
) =
    RecoveryRevocation(
        access = VpnRecoveryStore.access,
        owner = owner,
        clear = ::clear,
        report = { attempt, cleared ->
            Phase4Mark.emit(
                "vpn_recovery_checkpoint",
                mapOf("operation" to "clear", "reason" to reason, "session_id" to sessionId,
                    "attempt" to attempt, "result" to cleared),
            )
        },
        scope = GlobalState,
        lifecycle = State.runLock,
    )
