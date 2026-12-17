package com.follow.clash.service

import com.follow.clash.common.AccessControlMode
import com.follow.clash.service.models.AccessControlProps
import com.follow.clash.service.models.SessionSnapshot
import com.follow.clash.service.models.SessionState
import com.follow.clash.service.models.VpnOptions
import com.follow.clash.service.modules.PhysicalNetworkSnapshot
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeout
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class CheckpointRecoveryLoopTest {
    private val checkpoint = VpnRecoveryCheckpoint(
        installEpoch = 1, sessionId = 2, startedAt = 3, state = SessionState.RUNNING,
        setup = QuickSetupPayload("{}", "{}"),
        options = VpnOptions(
            true, 7890, false, false,
            AccessControlProps(false, AccessControlMode.REJECT_SELECTED, emptyList(), emptyList()),
            false, false, emptyList(), "mixed", emptyList(),
        ),
        updatedAt = 4,
    )

    @Test
    fun earlyTerminalFailureBelongsOnlyToTheStillAuthorizedClaim() = runBlocking {
        val claim = RecoveryClaim(checkpoint)
        val replacement = RecoveryClaim(checkpoint)
        for ((snapshot, authorized) in listOf(
            claim.starting to true, claim.starting to false, replacement.starting to true,
        )) {
            val trace = mutableListOf<String>()
            CheckpointRecoveryLoop(Mutex(), longArrayOf(500), { 0 }).run(
                priorFailures = 0,
                stepLocked = { _, _ -> RecoveryStep.FAILED },
                retryLocked = {
                    claim.reportTerminalFailure(snapshot, { authorized }) {
                        trace.add("terminal")
                        error("diagnostics must not affect cleanup")
                    }
                    trace.add("stop")
                    false
                },
                refresh = {},
                report = { attempt, step -> trace.add("$attempt:$step") },
            )
            val expected = if (snapshot === claim.starting && authorized) {
                listOf("1:FAILED", "terminal", "stop")
            } else listOf("1:FAILED", "stop")
            assertEquals(expected, trace)
        }
    }

    @Test
    fun queuedRecoveryIsStoppableBeforeTheFirstStepAndOldCompletionCannotHideReplacement() {
        val old = RecoveryClaim(checkpoint)
        val next = RecoveryClaim(checkpoint)
        val queue = QueuedRecovery()
        val stopped = SessionSnapshot.stopped()
        queue.schedule(old)
        assertTrue(queue.expose(stopped) === old.starting)
        queue.clear()
        assertTrue(queue.expose(stopped) === stopped)
        queue.schedule(next)
        queue.clear(old)
        assertTrue(queue.expose(stopped) === next.starting)
        assertTrue(queue.expose(old.starting) === old.starting)
    }

    @Test
    fun serviceReplacementCleansOnlyItsInterruptedClaimAndChargesTheRemainingBudget() = runBlocking {
        val old = RecoveryClaim(checkpoint)
        assertTrue(old.interrupted(old.starting))
        assertFalse(old.interrupted(old.starting.copy()))
        assertFalse(old.interrupted(RecoveryClaim(checkpoint).starting))
        for (prior in 1..2) {
            val trace = mutableListOf<String>()
            val lock = Mutex()
            val replacement = CheckpointRecoveryLoop(
                lock, longArrayOf(500, 1500, 3000), { 0 },
                backoff = { trace.add("backoff:$it") },
                interrupted = true,
            )
            replacement.run(
                prior, { _, _ -> trace.add("start"); RecoveryStep.COMMITTED },
                { failures ->
                    assertTrue(lock.isLocked)
                    trace.add("cleanup:$failures")
                    failures < VPN_RECOVERY_MAX_FAILURES
                },
                { trace.add("refresh") },
                { _, _ -> },
            )
            val expected = if (prior == 1) listOf("cleanup:2", "backoff:1500", "refresh", "start")
                else listOf("cleanup:3")
            assertEquals(expected, trace)
        }
    }

    private class Fixture {
        val lock = Mutex()
        val config = SmartPauseConfig(true, listOf("10.1.0.0/16"))
        val policy = SmartPausePolicy()
        var time = 0L
        var network: PhysicalNetworkSnapshot? = null
        var valid = true
        var tun = false
        var listeners = false
        var state = SessionState.STARTING
        var setups = 0
        var transitions = 0
        var saves = 0
        var cleanups = 0
        var cleanupOk = true
        var onWait: suspend (Long) -> Unit = { time += it }
        var start: () -> Boolean = { true }
        var save: () -> Boolean = { true }
        val results = mutableListOf<Pair<Int, RecoveryStep>>()
        val retries = mutableListOf<Long>()
        val loop = CheckpointRecoveryLoop(
            lock, longArrayOf(500, 1500, 3000), { time },
            wait = { _, duration ->
                assertFalse(lock.isLocked)
                onWait(duration)
            },
            backoff = {
                assertFalse(lock.isLocked)
                assertFalse(tun || listeners)
                assertEquals(SessionState.STARTING, state)
                retries.add(it)
            },
        )

        suspend fun recover(priorFailures: Int = 0) {
            loop.run(
                priorFailures,
                stepLocked = step@{ first, exhausted ->
                    assertTrue(lock.isLocked)
                    if (!valid) return@step RecoveryStep.INVALIDATED
                    if (first) setups++
                    val desired = policy.desiredState(
                        config, state, classifySmartPauseNetwork(network, config.trustedNetworks),
                        exhausted, recovering = true,
                    )
                    val action = smartPauseActionFor(state, desired, recovering = true)
                    if (action == SmartPauseAction.RETRY) return@step RecoveryStep.WAITING
                    val committed = commitRecoveredSession(
                        current = { valid },
                        transition = {
                            transitions++
                            tun = action == SmartPauseAction.START
                            listeners = tun
                            start()
                        },
                        persist = { saves++; save() },
                        publish = { state = if (tun) SessionState.RUNNING else SessionState.PAUSED },
                    )
                    if (committed) RecoveryStep.COMMITTED else RecoveryStep.FAILED
                },
                retryLocked = { failures ->
                    assertTrue(lock.isLocked)
                    cleanups++
                    if (cleanupOk) {
                        tun = false
                        listeners = false
                        if (failures >= VPN_RECOVERY_MAX_FAILURES) state = SessionState.STOPPED
                    } else {
                        state = SessionState.STOPPING
                    }
                    state == SessionState.STARTING
                },
                refresh = { assertFalse(lock.isLocked) },
                report = { attempt, step -> results.add(attempt to step) },
            )
        }

        fun wifi(vararg ip: String) = PhysicalNetworkSnapshot(1, 9, "wifi", ip.toList(), emptyList())
    }

    @Test
    fun unknownThenFailedPhysicalStartRetriesWithoutFurtherNetworkEvents() = runBlocking {
        val f = Fixture()
        f.onWait = {
            f.time += 100
            f.network = f.wifi("192.0.2.1")
        }
        f.start = { f.transitions > 1 }
        f.recover()
        assertEquals(
            listOf(1 to RecoveryStep.WAITING, 1 to RecoveryStep.FAILED, 2 to RecoveryStep.COMMITTED),
            f.results,
        )
        assertEquals(2, f.setups)
        assertEquals(1, f.cleanups)
        assertEquals(1, f.saves)
        assertEquals(SessionState.RUNNING, f.state)
    }

    @Test
    fun delayedPauseFailureSharesPersistedBudgetWithImmediateFailure() = runBlocking {
        val f = Fixture()
        f.network = f.wifi()
        f.onWait = { f.network = f.wifi("10.1.1.4") }
        f.start = { false }
        f.recover(priorFailures = 1)
        assertEquals(listOf(1500L), f.retries)
        assertEquals(2, f.cleanups)
        assertEquals(0, f.saves)
        assertEquals(3 to RecoveryStep.FAILED, f.results.last())
        assertEquals(SessionState.STOPPED, f.state)
    }

    @Test
    fun failedSaveAfterPhysicalStartCleansTunAndListenersBeforeRetry() = runBlocking {
        val f = Fixture()
        f.onWait = { f.network = f.wifi("192.0.2.1") }
        f.save = {
            assertTrue(f.tun && f.listeners)
            f.saves == 2
        }
        f.recover()
        assertEquals(1, f.cleanups)
        assertEquals(listOf(500L), f.retries)
        assertEquals(2, f.saves)
        assertEquals(SessionState.RUNNING, f.state)
    }

    @Test
    fun cleanupHandoffNeverSchedulesAnotherRecovery() = runBlocking {
        val f = Fixture()
        f.start = { error("physical call failed") }
        f.cleanupOk = false
        f.recover()
        assertEquals(SessionState.STOPPING, f.state)
        assertTrue(f.retries.isEmpty())
        assertEquals(1, f.setups)
    }

    @Test
    fun noSnapshotAndMissingIpv4WaitForFixedBudgetEvenWithSignalStorms() = runBlocking {
        val missing = Fixture()
        missing.recover()
        assertEquals(5000L, missing.time)
        assertEquals(SessionState.RUNNING, missing.state)
        val storms = Fixture()
        storms.network = storms.wifi()
        storms.onWait = { storms.time += minOf(100L, it) }
        storms.recover()
        assertEquals(5000L, storms.time)
        assertEquals(1, storms.transitions)
        val none = Fixture()
        none.network = none.wifi().copy(networkId = null)
        none.recover()
        assertEquals(0L, none.time)
        assertEquals(SessionState.RUNNING, none.state)
    }

    @Test
    fun observerLosingItsCompletionCannotKeepTheLockOrBlockTheBudget() = runBlocking {
        withTimeout(2_000L) {
            val lock = Mutex()
            val loop = CheckpointRecoveryLoop(lock, longArrayOf(5L), { 0L })
            var attempts = 0
            loop.run(
                0,
                { _, _ -> attempts++; RecoveryStep.COMMITTED },
                { error("no retry") },
                {
                    assertFalse(lock.isLocked)
                    CompletableDeferred<Unit>().await()
                },
                { _, _ -> },
            )
            assertEquals(1, attempts)
        }
    }

    @Test
    fun policyWakeResumesOriginalAttemptWithoutStartingTwice() = runBlocking {
        withTimeout(2_000L) {
            val lock = Mutex()
            val loop = CheckpointRecoveryLoop(lock, longArrayOf(60_000L), { 0L })
            val entered = CompletableDeferred<Unit>()
            val results = mutableListOf<Pair<Int, RecoveryStep>>()
            val job = launch {
                loop.run(
                    0,
                    { first, _ ->
                        if (first) {
                            entered.complete(Unit)
                            RecoveryStep.WAITING
                        } else RecoveryStep.COMMITTED
                    },
                    { error("no retry") }, {},
                    { attempt, step -> results.add(attempt to step) },
                )
            }
            entered.await()
            lock.withLock { repeat(5) { loop.wake() } }
            job.join()
            assertEquals(listOf(1 to RecoveryStep.WAITING, 1 to RecoveryStep.COMMITTED), results)
        }
    }

    @Test
    fun explicitStopOwnsTheLockDuringWaitAndLateSignalCannotStart() = runBlocking {
        withTimeout(2_000L) {
            val lock = Mutex()
            val entered = CompletableDeferred<Unit>()
            val loop = CheckpointRecoveryLoop(lock, longArrayOf(60_000L), { 0L })
            var steps = 0
            val job = launch {
                loop.run(
                    0, { _, _ -> steps++; entered.complete(Unit); RecoveryStep.WAITING },
                    { error("no retries after stop") }, {}, { _, _ -> },
                )
            }
            entered.await()
            lock.withLock { job.cancel() }
            job.cancelAndJoin()
            loop.wake()
            assertEquals(1, steps)
        }
    }

    @Test
    fun staleSessionNeverPublishesLateStartOrCheckpointAcknowledgement() = runBlocking {
        for (duringStart in listOf(true, false)) {
            var owned = true
            var saved = false
            val result = commitRecoveredSession(
                current = { owned },
                transition = { owned = !duringStart; true },
                persist = { saved = true; owned = false; true },
                publish = { error("superseded session") },
            )
            assertFalse(result)
            assertEquals(!duringStart, saved)
        }
    }
}
