package com.follow.clash.service

import com.follow.clash.service.models.SessionSnapshot
import com.follow.clash.service.models.SessionState
import com.follow.clash.service.models.SessionTransitions
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeoutOrNull

internal enum class RecoveryStep { WAITING, COMMITTED, FAILED, INVALIDATED }

/** Process-local marker only. An explicit Start never receives this claim. */
internal class RecoveryClaim(val checkpoint: VpnRecoveryCheckpoint) {
    val starting = SessionTransitions.starting(checkpoint.sessionId, checkpoint.startedAt)

    fun interrupted(snapshot: SessionSnapshot) = starting === snapshot
}

// Guarded by the lifecycle monitor. The Binder can cancel a recovery even
// before its coroutine acquires runLock. A late completion cannot hide a
// newer request, including one with the same checkpoint/session ID.
internal class QueuedRecovery {
    private var queued: RecoveryClaim? = null

    fun schedule(claim: RecoveryClaim) { queued = claim }
    fun clear(claim: RecoveryClaim? = null) {
        if (claim == null || claim === queued) queued = null
    }

    fun expose(active: SessionSnapshot): SessionSnapshot =
        if (active.state == SessionState.STOPPED) queued?.starting ?: active else active
}

/**
 * A single job owns setup, policy waiting and recovery retries. Each invocation
 * has its own signal channel. Neither a policy callback nor a timer can start a
 * service on its own. Only locked steps read the current network and session.
 */
internal class CheckpointRecoveryLoop(
    private val lock: Mutex,
    private val delays: LongArray,
    private val now: () -> Long,
    private val wait: suspend (Channel<Unit>, Long) -> Unit = { channel, millis ->
        withTimeoutOrNull(millis) { channel.receive() }
    },
    private val backoff: suspend (Long) -> Unit = { delay(it) },
    private val interrupted: Boolean = false,
) {
    private val signals = Channel<Unit>(Channel.CONFLATED)

    fun wake() {
        signals.trySend(Unit)
    }

    // Network observation can outlive its consumer or lose a completion on
    // uninstall. Use the latest known snapshot when the refresh does not reply.
    private suspend fun refreshSnapshot(refresh: suspend (Boolean) -> Unit, first: Boolean) {
        try {
            withTimeoutOrNull(delays.first()) { refresh(first) }
        } catch (_: Exception) {
            currentCoroutineContext().ensureActive()
        }
    }

    suspend fun run(
        priorFailures: Int,
        stepLocked: suspend (first: Boolean, exhausted: Boolean) -> RecoveryStep,
        retryLocked: suspend (failures: Int) -> Boolean,
        refresh: suspend (first: Boolean) -> Unit,
        report: (attempt: Int, step: RecoveryStep) -> Unit,
    ) {
        var failures = priorFailures
        var takeover = interrupted
        while (failures < VPN_RECOVERY_MAX_FAILURES) {
            if (!takeover) refreshSnapshot(refresh, true)
            var first = true
            var elapsedIntervals = 0
            var deadline = 0L
            while (true) {
                val outcome = lock.withLock {
                    val step = try {
                        // A replaced service might have left a live TUN. The
                        // new owner must pay for and clean that attempt first.
                        if (takeover) RecoveryStep.FAILED else stepLocked(first, elapsedIntervals == delays.size)
                    } catch (failure: CancellationException) {
                        currentCoroutineContext().ensureActive()
                        RecoveryStep.FAILED
                    } catch (_: Exception) {
                        RecoveryStep.FAILED
                    }
                    // Missing signals must never leave a STARTING session with
                    // no owner. A policy that still cannot decide must fail.
                    val resolved = if (step == RecoveryStep.WAITING && elapsedIntervals == delays.size) {
                        RecoveryStep.FAILED
                    } else step
                    report(failures + 1, resolved)
                    if (resolved == RecoveryStep.FAILED && !retryLocked(++failures)) return
                    resolved
                }
                when (outcome) {
                    RecoveryStep.COMMITTED, RecoveryStep.INVALIDATED -> return
                    RecoveryStep.FAILED -> {
                        takeover = false
                        break
                    }
                    RecoveryStep.WAITING -> {
                        if (first) deadline = now() + delays.first()
                        first = false
                        val remaining = deadline - now()
                        if (remaining > 0) wait(signals, remaining)
                        // Repeated callbacks cannot extend the wait window.
                        if (now() >= deadline) {
                            elapsedIntervals++
                            if (elapsedIntervals < delays.size) deadline += delays[elapsedIntervals]
                            refreshSnapshot(refresh, false)
                        }
                    }
                }
            }
            if (failures < VPN_RECOVERY_MAX_FAILURES) {
                backoff(delays[(failures - 1).coerceAtMost(delays.lastIndex)])
            }
        }
    }
}

/** A physical receipt alone never authorizes publication of a recovered VPN. */
internal suspend fun commitRecoveredSession(
    current: () -> Boolean,
    transition: suspend () -> Boolean,
    persist: () -> Boolean,
    publish: () -> Unit,
): Boolean {
    if (!current() || !transition() || !current()) return false
    if (!persist() || !current()) return false
    publish()
    return true
}
