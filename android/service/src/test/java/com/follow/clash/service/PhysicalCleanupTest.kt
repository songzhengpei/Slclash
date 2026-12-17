package com.follow.clash.service

import com.follow.clash.service.models.ServiceErrorCode
import com.follow.clash.service.models.ServiceOperationResult
import com.follow.clash.service.models.SessionSnapshot
import com.follow.clash.service.models.SessionState
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.yield
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class PhysicalCleanupTest {
    private class Fixture {
        val lock = Mutex()
        private val clock = Channel<Unit>(Channel.UNLIMITED)
        val delays = mutableListOf<Long>()
        var exhausted = 0
        val cleanup = PhysicalCleanup(lock, onExhausted = { exhausted++ }) { delays += it; clock.receive() }
        var snapshot = SessionSnapshot(7, SessionState.STOPPING, lastErrorCode = "initial")
        var generation = 12L
        var physical = Any()
        var instance = 1
        var calls = 0
        var finished = 0
        var receipt = CleanupReceipt()
        var fake: suspend () -> ServiceOperationResult = { ServiceOperationResult.success() }

        suspend fun start(scope: CoroutineScope, fresh: Boolean = true, confirmed: Boolean = true) {
            val owner = instance
            lock.withLock {
                if (fresh) {
                    receipt = CleanupReceipt().also { it.confirmed = confirmed }
                    val first = physicalStop {
                        calls++
                        error("initial")
                    }
                    assertFalse(first.success)
                    snapshot = cleanup.resolveLocked(snapshot, generation, physical, first, receipt)
                }
                cleanup.resumeLocked(
                    scope,
                    owns = { owner == instance && it.owns(snapshot, generation, physical) },
                    stop = {
                        assertTrue(lock.isLocked)
                        calls++
                        fake()
                    },
                    finish = {
                        assertTrue(lock.isLocked)
                        snapshot = it
                        finished++
                    },
                )
            }
            yield()
        }

        suspend fun tick() {
            clock.send(Unit)
            yield()
        }
    }

    @Test
    fun failedStopCompletesWithoutAdditionalUserOrNetworkEvents() = runBlocking {
        val f = Fixture()
        f.start(this)
        assertEquals(SessionState.STOPPING, f.snapshot.state)
        assertFalse(f.lock.isLocked)
        f.tick()
        assertEquals(2, f.calls)
        assertEquals(1, f.finished)
        assertEquals(SessionState.STOPPED, f.snapshot.state)
        assertEquals(listOf(500L), f.delays)
        assertEquals(0, f.exhausted)
    }

    @Test
    fun stopCanBeRetriedManuallyAfterBudgetAndServiceHandover() = runBlocking {
        val f = Fixture()
        f.fake = {
            if (f.calls == 2) error("binder timeout")
            ServiceOperationResult.failure("listener")
        }
        val old = Job()
        f.start(CoroutineScope(coroutineContext + old))
        f.tick()
        old.cancel()
        f.instance++
        f.start(this, fresh = false)
        repeat(4) { f.tick() }
        assertEquals(4, f.calls)
        assertEquals(0, f.finished)
        assertEquals("initial", f.snapshot.lastErrorMessage)
        assertEquals(SessionState.STOPPING, f.snapshot.state)
        assertEquals(listOf(500L, 1500L, 1500L, 3000L), f.delays)
        assertEquals(1, f.exhausted)
        f.start(this, fresh = false)
        assertEquals(1, f.exhausted)
        assertEquals(4, f.calls)
        f.fake = { ServiceOperationResult.success() }
        f.start(this)
        f.tick()
        assertEquals(6, f.calls)
        assertEquals(1, f.finished)
    }

    @Test
    fun cancelledOrReplacedOwnerCannotStopTheNextSession() = runBlocking {
        repeat(6) { change ->
            val f = Fixture()
            f.start(this)
            f.lock.withLock {
                when (change) {
                    0 -> f.generation++
                    1 -> f.physical = Any()
                    2 -> f.snapshot = f.snapshot.copy(sessionId = 9)
                    3 -> f.snapshot = f.snapshot.copy(state = SessionState.RUNNING)
                    4 -> f.instance++
                    5 -> f.cleanup.cancelLocked()
                }
            }
            f.tick()
            assertEquals(1, f.calls)
            assertEquals(0, f.finished)
        }
    }

    @Test
    fun oldStopMustFinishBeforeAnotherWorkerCanAcquireTheSession() = runBlocking {
        val f = Fixture()
        val release = CompletableDeferred<Unit>()
        f.fake = { release.await(); ServiceOperationResult.success() }
        f.start(this)
        f.tick()
        assertEquals(2, f.calls)
        assertTrue(f.lock.isLocked)
        f.instance++
        val handover = async { f.start(this@runBlocking, fresh = false) }
        yield()
        assertFalse(handover.isCompleted)
        assertEquals(0, f.finished)
        release.complete(Unit)
        handover.await()
        assertEquals(2, f.calls)
        assertEquals(1, f.finished)
        assertEquals(SessionState.STOPPED, f.snapshot.state)
    }

    @Test
    fun lateStorageConfirmationIsIndependentOfPhysicalCompletion() = runBlocking {
        for (confirmedFirst in listOf(true, false)) {
            val f = Fixture()
            f.start(this, confirmed = false)
            assertFalse(f.receipt.confirmed)
            if (confirmedFirst) f.lock.withLock { f.receipt.confirmed = true }
            f.tick()
            assertEquals(SessionState.STOPPED, f.snapshot.state)
            assertEquals(
                if (confirmedFirst) null else ServiceErrorCode.RECOVERY_REVOCATION_PENDING,
                f.snapshot.lastErrorCode,
            )
        }
    }

    @Test
    fun revokeFailureCanFinishListenerCleanupAfterLosingItsDelegate() = runBlocking {
        val f = Fixture()
        val revoked = SessionSnapshot.stopped(ServiceErrorCode.VPN_REVOKED, "revoked")
        val receipt = CleanupReceipt(revoked).apply { confirmed = false }
        f.lock.withLock {
            val failure = physicalStop { error("listener") }
            f.snapshot = f.cleanup.resolveLocked(f.snapshot, 2L, f.physical, failure, receipt)
            receipt.attempts = 2
            assertEquals(SessionState.STOPPING, f.snapshot.state)
            assertTrue(f.cleanup.receiptLocked() === receipt)
            f.cleanup.cancelLocked()
            f.snapshot = f.cleanup.resolveLocked(f.snapshot, 3L, null, failure, receipt)
            f.cleanup.resumeLocked(
                this@runBlocking, { it.owns(f.snapshot, 3L, null) },
                { ServiceOperationResult.success() }, { f.snapshot = it },
            )
        }
        yield()
        f.tick()
        assertEquals(revoked.withRevocation(false), f.snapshot)
        assertEquals(listOf(3000L), f.delays)
        assertEquals(SessionState.STOPPED, f.snapshot.state)
    }

    @Test
    fun binderStopRejectsStaleSessionIds() {
        assertTrue(matchesStopRequest(null, 9))
        assertTrue(matchesStopRequest(9, 9))
        assertFalse(matchesStopRequest(8, 9))
        assertFalse(matchesStopRequest(0, 0))
    }
}
