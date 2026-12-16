package com.follow.clash.service

import kotlinx.coroutines.CompletableDeferred

// Binder requests race the Android revocation callback before either can
// take runLock. Only a fresh Start may reopen access, and only after the
// preceding physical stop has finished. Never wait while holding this monitor.
internal class ServiceLifecycle(private val access: RecoveryAccess) {
    @Volatile var version = 0L
        private set
    private var stopping: CompletableDeferred<Unit>? = null

    data class Start(
        val version: Long,
        val owner: RecoveryAccess.Generation,
        val previousStop: CompletableDeferred<Unit>?,
    )

    @Synchronized fun start() = Start(++version, access.current, stopping)

    @Synchronized fun accept(start: Start) =
        version == start.version && start.previousStop?.isCompleted != false &&
            access.acceptStart(start.owner)

    @Synchronized fun smartRequest(): Long? =
        if (access.current.blocked) null else ++version

    @Synchronized fun invalidate() { version++ }

    // The caller also invalidates recovery under this monitor.
    fun stopping(): CompletableDeferred<Unit> {
        version++
        return CompletableDeferred<Unit>().also { stopping = it }
    }

    class DormantStop(
        val version: Long,
        val owner: RecoveryAccess.Generation,
        val done: CompletableDeferred<Unit>,
    )

    // Caller owns this monitor and has checked STOPPED. Acquire the gate
    // before launching any work, including disk inspection under runLock.
    fun reserveDormantStop(): DormantStop {
        val done = stopping()
        return DormantStop(version, access.invalidate(), done)
    }

    fun owns(stop: DormantStop) = stop.owner === access.current

    @Synchronized fun finishEmptyStop(stop: DormantStop): Boolean {
        if (stop.owner !== access.current) return false
        // A newer Start already captured this blocked owner. Let it open
        // the gate itself after done, without replacing its token here.
        if (version == stop.version) access.acceptStart(stop.owner)
        return true
    }

    // After the first physical stop begins, queued Start and smart commands
    // must observe its committed or restored session under runLock. Only an
    // actual shutdown can take over finalization from a settings replacement.
    fun ownsSettings(intent: Long, owner: RecoveryAccess.Generation, touched: Boolean) =
        allows(owner) && (touched || intent == version)

    @Synchronized fun detach(owner: RecoveryAccess.Generation?, clear: () -> Unit): Boolean {
        if (owner != null && !allows(owner)) return false
        clear()
        return true
    }

    fun allows(owner: RecoveryAccess.Generation) =
        !owner.blocked && owner === access.current
}
