package com.follow.clash.service

import com.follow.clash.common.Phase4Mark
import com.follow.clash.service.models.ServiceErrorCode
import com.follow.clash.service.models.ServiceOperationResult
import com.follow.clash.service.models.SessionSnapshot
import com.follow.clash.service.models.SessionState
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

// Releasing a listener and revoking the restart grant finish independently.
// Both callbacks are serialized by the session mutex.
internal class CleanupReceipt(val stopped: SessionSnapshot = SessionSnapshot.stopped()) {
    var confirmed = true
    var attempts = 0
    var exhaustionReported = false

    fun snapshot() = stopped.withRevocation(confirmed)
}

internal data class CleanupTarget(val sessionId: Long, val generation: Long, val delegate: Any?) {
    fun owns(snapshot: SessionSnapshot, currentGeneration: Long, current: Any?) =
        snapshot.state == SessionState.STOPPING && snapshot.sessionId == sessionId &&
            generation == currentGeneration && delegate === current
}

internal fun matchesStopRequest(expected: Long?, current: Long) =
    expected == null || (expected > 0L && expected == current)

internal suspend fun physicalStop(operation: suspend () -> ServiceOperationResult): ServiceOperationResult =
    try {
        operation()
    } catch (error: Exception) {
        ServiceOperationResult.failure(
            ServiceErrorCode.SERVICE_DISCONNECTED, error.message ?: "Physical cleanup failed",
        )
    }

// State owns the budget, RemoteService owns only the sleeping job. All mutations
// (including attach and cancel) happen under runLock. A new service can take
// over the remaining attempts, but cannot run a second stop while one is live.
internal class PhysicalCleanup(
    private val lock: Mutex,
    private val onExhausted: () -> Unit = { Phase4Mark.emit("vpn_stop_cleanup_exhausted") },
    private val wait: suspend (Long) -> Unit = { delay(it) },
) {
    private class Ticket(val target: CleanupTarget, val receipt: CleanupReceipt) {
        var stopped = false
    }

    private val delays = longArrayOf(500L, 1_500L, 3_000L)
    private var pending: Ticket? = null
    private var worker: Job? = null

    fun cancelLocked() {
        pending = null
        worker?.cancel()
        worker = null
    }

    fun receiptLocked(): CleanupReceipt? = pending?.receipt

    fun resolveLocked(
        current: SessionSnapshot,
        generation: Long,
        delegate: Any?,
        result: ServiceOperationResult,
        receipt: CleanupReceipt,
    ): SessionSnapshot {
        cancelLocked()
        if (result.success) return receipt.snapshot()
        pending = Ticket(CleanupTarget(current.sessionId, generation, delegate), receipt)
        return cleanupResolution(current, result).snapshot
    }

    fun resumeLocked(
        scope: CoroutineScope,
        owns: (CleanupTarget) -> Boolean,
        stop: suspend () -> ServiceOperationResult,
        finish: (SessionSnapshot) -> Unit,
    ) {
        val ticket = pending ?: return
        if (!owns(ticket.target)) return
        worker?.cancel()
        if (ticket.stopped) {
            cancelLocked()
            finish(ticket.receipt.snapshot())
            return
        }
        // A service handoff may have occurred during the final physical stop.
        // Count only after the current owner confirms its last attempt failed.
        fun reportExhaustion() {
            if (ticket.receipt.attempts == delays.size && !ticket.receipt.exhaustionReported) {
                ticket.receipt.exhaustionReported = true
                runCatching { onExhausted() }
            }
        }
        reportExhaustion()
        worker = scope.launch {
            while (ticket.receipt.attempts < delays.size) {
                wait(delays[ticket.receipt.attempts])
                lock.withLock {
                    if (pending !== ticket || !owns(ticket.target)) return@launch
                    ticket.receipt.attempts++
                    // A delegate timeout must unwind its non-cancellable Go
                    // command before releasing this mutex or scheduling again.
                    ticket.stopped = withContext(NonCancellable) { physicalStop(stop).success }
                    if (pending !== ticket || !owns(ticket.target)) return@launch
                    if (ticket.stopped) {
                        pending = null
                        worker = null
                        finish(ticket.receipt.snapshot())
                        return@launch
                    }
                    reportExhaustion()
                }
            }
            // Keep STOPPING and its original error. A new explicit stop
            // can replace this exhausted ticket with a fresh budget.
        }
    }
}
