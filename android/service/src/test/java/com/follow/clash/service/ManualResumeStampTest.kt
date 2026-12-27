package com.follow.clash.service

import com.follow.clash.service.models.SessionSnapshot
import com.follow.clash.service.models.SessionState
import com.follow.clash.service.modules.PhysicalNetworkSnapshot
import kotlinx.coroutines.runBlocking
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class ManualResumeStampTest {
    private val running = SessionSnapshot(31, SessionState.RUNNING, 40)
    private val version = "12:" + "a".repeat(32) + ":" + "b".repeat(64) + ":" + "c".repeat(64)
    private val config = SmartPauseConfig(
        enabled = true,
        trustedNetworks = listOf("10.2.0.0/16", "10.3.0.1"),
        triggerApplications = listOf("example.alpha", "example.beta"),
    )
    private val wifi = PhysicalNetworkSnapshot(1, 90, "wifi", listOf("10.2.0.8"), emptyList())

    private fun proof(
        session: SessionSnapshot = running,
        revision: String? = version,
        rules: SmartPauseConfig = config,
        boot: Int = 8,
        network: PhysicalNetworkSnapshot? = wifi,
        app: Long? = null,
    ) = ManualResumeStamp.capture(session, revision, rules, boot, network, app)

    @Test
    fun trustedResumeSurvivesBindingRebindAndFreshPolicyUntilTriggerClears() = runBlocking {
        val policy = SmartPausePolicy()
        var binding: ManualResumeBinding? = null
        assertTrue(
            policy.commitResume(true) {
                assertTrue(policy.manualOverride)
                binding = ManualResumeBinding(requireNotNull(proof()), version)
                true
            },
        )
        val rebound = requireNotNull(
            requireNotNull(binding).rebindForVersion(running, version, config, 8, policy.manualOverride),
        )
        val decision = resumeContinuity(
            rebound.stamp,
            proof(network = wifi.copy(generation = 42)),
            awaitingNetwork = false,
        )
        val fresh = SmartPausePolicy()
        fresh.markManualResume(decision == ResumeContinuity.CONTINUED)
        fun evaluate(network: SmartPausePhysicalNetwork) = fresh.desiredState(
            config, running.state, network, unknownExhausted = false,
        )
        assertEquals(SmartPauseDesiredState.RUNNING, evaluate(SmartPausePhysicalNetwork.TRUSTED_WIFI))
        assertEquals(SmartPauseDesiredState.RUNNING, evaluate(SmartPausePhysicalNetwork.CELLULAR))
        assertFalse(fresh.manualOverride)
        assertEquals(SmartPauseDesiredState.PAUSED, evaluate(SmartPausePhysicalNetwork.TRUSTED_WIFI))
    }

    @Test
    fun unknownNetworkWaitsOnlyWithinRecoveryBudget() {
        val proof = requireNotNull(proof())
        assertEquals(ResumeContinuity.WAITING, resumeContinuity(proof, null, true))
        assertEquals(ResumeContinuity.UNPROVEN, resumeContinuity(proof, null, false))
        assertEquals(ResumeContinuity.UNPROVEN, resumeContinuity(null, null, true))
        assertEquals(ResumeContinuity.CONTINUED, resumeContinuity(proof, proof, false))
    }

    @Test
    fun freshSessionNewBootAndChangedOwnerContentOrRulesNeverBorrowProtection() {
        val old = requireNotNull(proof())
        assertFalse(old.continues(proof(session = running.copy(sessionId = 32))))
        assertFalse(old.continues(proof(session = running.copy(startedAt = 41))))
        assertFalse(old.continues(proof(boot = 9)))
        assertFalse(old.continues(proof(boot = -1)))
        assertFalse(old.continues(proof(revision = version.replace('a', 'd'))))
        assertFalse(old.continues(proof(revision = version.replace('b', 'd'))))
        assertFalse(old.continues(proof(revision = null)))
        assertFalse(old.continues(proof(rules = config.copy(triggerApplications = emptyList()))))
        assertFalse(old.continues(proof(rules = config.copy(trustedNetworks = listOf("10.2.0.0/24")))))
        assertTrue(old.continues(proof(rules = config.copy(trustedNetworks = config.trustedNetworks.reversed()))))
        assertTrue(old.continues(proof(revision = version.replace('c', 'd'))))
        assertFalse(old.continues(proof(network = wifi.copy(networkId = 91))))
        assertFalse(old.continues(proof(network = wifi.copy(ipv4Addresses = listOf("10.2.0.9")))))
    }

    @Test
    fun liveProfileSwitchKeepsOverrideWithoutBorrowingNewTriggers() {
        val other = version.replace("12:", "34:").replace('a', 'd').replace('b', 'e')
        val original = requireNotNull(proof())
        val moved = requireNotNull(original.rebindLive(running, version, other, config, 8))
        val policy = SmartPausePolicy()
        assertEquals(
            ResumeContinuity.CONTINUED,
            policy.recheckManualResume(moved, proof(revision = other), false),
        )
        assertEquals(
            SmartPauseDesiredState.RUNNING,
            policy.desiredState(config, running.state, SmartPausePhysicalNetwork.TRUSTED_WIFI, false),
        )
        assertFalse(moved.continues(original))
        assertFalse(moved.continues(proof(revision = other, network = wifi.copy(networkId = 91))))
        assertEquals(
            SmartPauseDesiredState.RUNNING,
            policy.desiredState(config, running.state, SmartPausePhysicalNetwork.CELLULAR, false),
        )
        assertEquals(
            SmartPauseDesiredState.PAUSED,
            policy.desiredState(config, running.state, SmartPausePhysicalNetwork.TRUSTED_WIFI, false),
        )
        val app = requireNotNull(proof(network = null, app = 123))
        val rebound = requireNotNull(app.rebindLive(running, version, other, config, 8))
        assertTrue(rebound.continues(proof(revision = other, network = null, app = 123)))
        assertFalse(rebound.continues(proof(revision = other, network = null, app = 456)))
        assertNull(original.rebindLive(running.copy(sessionId = 32), version, other, config, 8))
        assertNull(original.rebindLive(running.copy(state = SessionState.PAUSED), version, other, config, 8))
        assertNull(original.rebindLive(running, other, version, config, 8))
        assertNull(original.rebindLive(running, version, other, config, 9))
        assertNull(original.rebindLive(running, version, other, config.copy(triggerApplications = emptyList()), 8))
        assertNull(original.rebindLive(running, version, null, config, 8))
    }

    @Test
    fun bindingRebindRejectsInactiveOverrideOrMismatchedSessionOrRules() {
        val binding = ManualResumeBinding(requireNotNull(proof()), version)
        val next = version.replace("12:", "34:").replace('b', 'e')
        val rebound = requireNotNull(binding.rebindForVersion(running, next, config, 8, overrideActive = true))
        assertEquals(next, rebound.version)
        assertNull(binding.rebindForVersion(running, next, config, 8, overrideActive = false))
        assertNull(binding.rebindForVersion(running.copy(state = SessionState.PAUSED), next, config, 8, true))
        assertNull(binding.rebindForVersion(running.copy(startedAt = 44), next, config, 8, true))
        assertNull(binding.rebindForVersion(running, next, config, 9, true))
        assertNull(binding.rebindForVersion(running, next, config.copy(enabled = false), 8, true))
        assertNull(binding.rebindForVersion(running, null, config, 8, true))
        assertNull(binding.copy(version = next).rebindForVersion(running, version, config, 8, true))
    }

    @Test
    fun overlapRequiresOneUninterruptedOriginalCondition() {
        val old = requireNotNull(proof(app = 123))
        assertTrue(old.continues(proof()))
        assertTrue(old.continues(proof(network = null, app = 123)))
        assertFalse(old.continues(proof(network = null, app = 456)))
        assertFalse(old.continues(proof(network = wifi.copy(networkId = 91), app = 456)))
    }

    @Test
    fun livePolicyRevokesBeforeItCanAdoptAConflatedReplacement() {
        val policy = SmartPausePolicy()
        policy.markManualResume(true)
        val oldWifi = proof()
        val newWifi = proof(network = wifi.copy(networkId = 91))
        assertEquals(ResumeContinuity.UNPROVEN, policy.recheckManualResume(oldWifi, newWifi, false))
        assertEquals(
            SmartPauseDesiredState.PAUSED,
            policy.desiredState(config, running.state, SmartPausePhysicalNetwork.TRUSTED_WIFI, false),
        )
        policy.markManualResume(true)
        val oldHold = proof(network = null, app = 131)
        val newHold = proof(network = null, app = 41_000)
        assertEquals(ResumeContinuity.UNPROVEN, policy.recheckManualResume(oldHold, newHold, false))
        assertEquals(
            SmartPauseDesiredState.PAUSED,
            policy.desiredState(
                config, running.state, SmartPausePhysicalNetwork.CELLULAR, false, applicationMatched = true,
            ),
        )
    }

    @Test
    fun liveHandoffRequiresObservedOverlapAndUnknownCannotExtendIt() {
        val policy = SmartPausePolicy()
        policy.markManualResume(true)
        val wifiOnly = proof()
        val both = proof(app = 123)
        val appOnly = proof(network = null, app = 123)
        assertEquals(ResumeContinuity.WAITING, policy.recheckManualResume(wifiOnly, appOnly, true))
        assertTrue(policy.manualOverride)
        assertEquals(ResumeContinuity.UNPROVEN, policy.recheckManualResume(wifiOnly, appOnly, false))
        assertFalse(policy.manualOverride)
        policy.markManualResume(true)
        assertEquals(ResumeContinuity.CONTINUED, policy.recheckManualResume(wifiOnly, both, false))
        assertEquals(ResumeContinuity.CONTINUED, policy.recheckManualResume(both, appOnly, false))
        assertEquals(
            SmartPauseDesiredState.RUNNING,
            policy.desiredState(
                config, running.state, SmartPausePhysicalNetwork.CELLULAR, false, applicationMatched = true,
            ),
        )
        assertEquals(ResumeContinuity.UNPROVEN, policy.recheckManualResume(appOnly, wifiOnly, false))
        assertFalse(policy.manualOverride)
    }

    @Test
    fun foregroundHistoryReconstructsTheSameHoldButNeverAnotherVisit() {
        val rules = config.copy(trustedNetworks = emptyList())
        val selected = config.triggerApplications.toSet()
        fun replay(returnAt: Long?): ManualResumeStamp? {
            val condition = ForegroundAppCondition()
            condition.resumed("example.alpha", 100, selected, 100)
            condition.resumed("other", 200, selected, 200)
            if (returnAt != null) condition.resumed("example.beta", returnAt, selected, returnAt)
            assertTrue(condition.matches(selected, returnAt ?: 300))
            return proof(rules = rules, network = null, app = condition.copy().continuousSince())
        }
        val old = requireNotNull(replay(null))
        assertTrue(old.continues(replay(30_199)))
        assertFalse(old.continues(replay(30_200)))
        assertFalse(old.continues(proof(rules = rules, network = null)))
    }

    @Test
    fun failedCommitRollsBackIntentEvenWhenItThrows() = runBlocking {
        val policy = SmartPausePolicy()
        assertFalse(policy.commitResume(true) { false })
        assertFalse(policy.manualOverride)
        assertTrue(runCatching { policy.commitResume(true) { error("disk") } }.isFailure)
        assertFalse(policy.manualOverride)
        policy.markManualResume(true)
        assertFalse(policy.commitResume(false) { false })
        assertTrue(policy.manualOverride)
        policy.onSessionStopped()
        assertFalse(policy.manualOverride)
    }
}
