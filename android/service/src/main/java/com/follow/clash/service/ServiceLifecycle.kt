package com.follow.clash.service

import kotlinx.coroutines.CompletableDeferred
import java.util.concurrent.atomic.AtomicReference

internal class LifecycleAccess {
    class Generation(val blocked: Boolean)

    private val generation = AtomicReference(Generation(blocked = false))
    val current: Generation get() = generation.get()

    fun invalidate(): Generation = Generation(blocked = true).also(generation::set)

    fun acceptStart(expected: Generation): Boolean {
        if (!expected.blocked) return current === expected
        return generation.compareAndSet(expected, Generation(blocked = false))
    }
}

// Commands race the Android revocation callback before either can take runLock.
// Only a fresh Start may reopen access, and only after the preceding physical
// stop has finished. Never wait while holding this monitor.
internal class ServiceLifecycle(private val access: LifecycleAccess = LifecycleAccess()) {
    @Volatile var version = 0L
        private set
    private var stopping: CompletableDeferred<Unit>? = null

    val currentAccess: LifecycleAccess.Generation get() = access.current
    val isBlocked: Boolean get() = access.current.blocked

    data class Start(
        val version: Long,
        val owner: LifecycleAccess.Generation,
        val previousStop: CompletableDeferred<Unit>?,
    )

    @Synchronized fun start() = Start(++version, access.current, stopping)

    @Synchronized fun accept(start: Start): Boolean =
        version == start.version && start.previousStop?.isCompleted != false &&
            access.acceptStart(start.owner)

    @Synchronized fun smartRequest(): Long? =
        if (access.current.blocked) null else ++version

    @Synchronized fun invalidate(): LifecycleAccess.Generation {
        version++
        return access.invalidate()
    }

    @Synchronized fun stopping(): CompletableDeferred<Unit> {
        version++
        access.invalidate()
        return CompletableDeferred<Unit>().also { stopping = it }
    }

    fun ownsSettings(intent: Long, owner: LifecycleAccess.Generation, touched: Boolean): Boolean =
        allows(owner) && (touched || intent == version)

    @Synchronized fun detach(owner: LifecycleAccess.Generation?, clear: () -> Unit): Boolean {
        if (owner != null && !allows(owner)) return false
        clear()
        return true
    }

    fun allows(owner: LifecycleAccess.Generation): Boolean =
        !owner.blocked && owner === access.current
}
