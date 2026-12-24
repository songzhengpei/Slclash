package com.follow.clash.service

import com.follow.clash.service.models.SessionState
import com.follow.clash.service.modules.PhysicalNetworkSnapshot
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class SmartPausePolicyTest {
    @Test
    fun wifiTrustUsesPhoneOrDefaultGatewayButNeverVpnDnsOrStaleEvidence() {
        val wifi = PhysicalNetworkSnapshot(
            7, 123, "wifi", listOf("172.20.15.40"), listOf("192.168.1.1"),
            ipv4Gateways = listOf("172.20.8.1"),
        )
        for (rule in listOf("172.20.8.1", "172.20.8.0/24", "172.20.15.40", "172.20.8.0/21")) {
            val config = SmartPauseConfig(true, listOf(rule))
            val network = classifySmartPauseNetwork(wifi, config.trustedNetworks)
            assertEquals(SmartPausePhysicalNetwork.TRUSTED_WIFI, network)
            val policy = SmartPausePolicy()
            assertEquals(SmartPauseDesiredState.PAUSED, policy.desiredState(config, SessionState.RUNNING, network, false))
            policy.markManualResume(manualResumeTrusted(PausedResumeSource.USER, wifi, config))
            assertEquals(SmartPauseDesiredState.RUNNING, policy.desiredState(config, SessionState.RUNNING, network, false))
            assertFalse(manualResumeTrusted(PausedResumeSource.POLICY, wifi, config))
            assertFalse(manualResumeTrusted(PausedResumeSource.USER, wifi.copy(transport = "cellular"), config))
            assertFalse(manualResumeTrusted(PausedResumeSource.USER, wifi.copy(ipv4Addresses = emptyList()), config))
        }
        assertEquals(SmartPausePhysicalNetwork.UNTRUSTED_WIFI, classifySmartPauseNetwork(wifi, listOf("192.168.1.1")))
        val info = com.follow.clash.service.modules.NetworkInfo()
        val gateway = java.net.InetAddress.getByName("172.20.8.1")
        info.observeLink(emptyList(), listOf(gateway), listOf(gateway, java.net.InetAddress.getByName("0.0.0.0")))
        assertEquals(wifi.ipv4Gateways, info.ipv4Gateways)
        info.observeLink(null, emptyList())
        assertTrue(info.ipv4Gateways.isEmpty())
    }

    @Test
    fun explicitRestartDiscardsOldApplicationGraceWithoutBypassingLiveTriggers() {
        val config = SmartPauseConfig(true, listOf("192.168.100.0/24"),
            triggerApplications = listOf("app.a"))
        val condition = ForegroundAppCondition(retentionNotBeforeElapsed = 1_000)
        val selected = config.triggerApplications.toSet()
        condition.resumed("app.a", 100, selected, 100)
        condition.resumed("other", 500, selected, 500)
        val policy = SmartPausePolicy()
        fun evaluate(network: SmartPausePhysicalNetwork) = policy.desiredState(
            config, SessionState.RUNNING, network, false,
            applicationMatched = condition.matches(selected, 1_001),
        )
        assertEquals(SmartPauseDesiredState.RUNNING, evaluate(SmartPausePhysicalNetwork.CELLULAR))
        assertEquals(SmartPauseDesiredState.PAUSED, evaluate(SmartPausePhysicalNetwork.TRUSTED_WIFI))
        condition.reset()
        condition.resumed("app.a", 100, selected, 100)
        assertEquals(SmartPauseDesiredState.PAUSED, evaluate(SmartPausePhysicalNetwork.CELLULAR))
    }
    @Test
    fun applicationWindowExpiryOrPermissionResetCannotResumeTrustedNetwork() {
        val config = SmartPauseConfig(true, listOf("192.168.100.0/24"),
            triggerApplications = listOf("app.a"))
        val condition = ForegroundAppCondition()
        val policy = SmartPausePolicy()
        condition.resumed("app.a", 0, config.triggerApplications.toSet(), 0)
        condition.resumed("other", 100, config.triggerApplications.toSet(), 100)
        fun evaluate(network: SmartPausePhysicalNetwork, at: Long) = policy.desiredState(
            config, SessionState.PAUSED, network, false,
            applicationMatched = condition.matches(config.triggerApplications.toSet(), at),
        )
        assertEquals(SmartPauseDesiredState.PAUSED, evaluate(SmartPausePhysicalNetwork.CELLULAR, 30_099))
        assertEquals(SmartPauseDesiredState.PAUSED, evaluate(SmartPausePhysicalNetwork.TRUSTED_WIFI, 30_100))
        assertEquals(SmartPauseDesiredState.RUNNING, evaluate(SmartPausePhysicalNetwork.CELLULAR, 30_100))
        condition.resumed("app.a", 40_000, config.triggerApplications.toSet(), 40_000)
        condition.reset() // permission revoked / selections removed
        assertEquals(SmartPauseDesiredState.PAUSED, evaluate(SmartPausePhysicalNetwork.TRUSTED_WIFI, 40_001))
    }

    @Test
    fun stoppedOrStoppingSessionRemainsStoppedDuringHoldLockAndExpiry() {
        val config = SmartPauseConfig(true, triggerApplications = listOf("app.a"))
        val condition = ForegroundAppCondition()
        val policy = SmartPausePolicy()
        condition.resumed("app.a", 0, config.triggerApplications.toSet(), 0)
        condition.resumed("other", 100, config.triggerApplications.toSet(), 100)
        for (state in listOf(SessionState.STOPPED, SessionState.STOPPING)) {
            for (at in listOf(10_000L, 30_100L)) {
                assertEquals(SmartPauseDesiredState.NO_ACTION, policy.desiredState(config, state,
                    SmartPausePhysicalNetwork.CELLULAR, false,
                    applicationMatched = condition.matches(config.triggerApplications.toSet(), at)))
            }
            condition.freeze(40_000)
            assertEquals(SmartPauseDesiredState.NO_ACTION, policy.desiredState(config, state,
                SmartPausePhysicalNetwork.TRUSTED_WIFI, false, applicationMatched = true))
            condition.thaw(50_000)
        }
    }

    @Test
    fun applicationOnlyAndCombinedConditionsUseSamePolicy() {
        val policy = SmartPausePolicy()
        val appsOnly = SmartPauseConfig(enabled = true, triggerApplications = listOf("app.a", "app.b"))
        fun evaluate(state: String, matched: Boolean, config: SmartPauseConfig = appsOnly,
            network: SmartPausePhysicalNetwork = SmartPausePhysicalNetwork.UNKNOWN) =
            policy.desiredState(config, state, network, false, applicationMatched = matched)
        assertEquals(SmartPauseDesiredState.PAUSED, evaluate(SessionState.RUNNING, true))
        assertEquals(SmartPauseDesiredState.PAUSED, evaluate(SessionState.PAUSED, true))
        assertEquals(SmartPauseDesiredState.RUNNING, evaluate(SessionState.PAUSED, false))
        assertEquals(SmartPauseDesiredState.NO_ACTION, evaluate(SessionState.STOPPED, true))
        assertEquals(SmartPauseDesiredState.NO_ACTION, evaluate(SessionState.STOPPING, true))
        assertEquals(SmartPauseDesiredState.PAUSED, policy.desiredState(appsOnly, SessionState.STARTING,
            SmartPausePhysicalNetwork.UNKNOWN, false, recovering = true, applicationMatched = true))
        val combined = appsOnly.copy(trustedNetworks = listOf("192.168.100.0/24"))
        assertEquals(SmartPauseDesiredState.PAUSED, evaluate(SessionState.PAUSED, false, combined,
            SmartPausePhysicalNetwork.TRUSTED_WIFI))
        assertEquals(SmartPauseDesiredState.PAUSED, evaluate(SessionState.RUNNING, true, combined,
            SmartPausePhysicalNetwork.CELLULAR))
        assertEquals(SmartPauseDesiredState.RUNNING, evaluate(SessionState.PAUSED, false, combined,
            SmartPausePhysicalNetwork.CELLULAR))
        assertEquals(SmartPauseDesiredState.RUNNING, evaluate(SessionState.PAUSED, true, appsOnly.copy(enabled = false)))
    }

    @Test
    fun applicationManualResumeOverrideLastsUntilAllTriggersClear() {
        val policy = SmartPausePolicy()
        val config = SmartPauseConfig(true, listOf("192.168.100.0/24"), triggerApplications = listOf("app.a"))
        policy.markManualResume(true)
        assertEquals(SmartPauseDesiredState.RUNNING, policy.desiredState(config, SessionState.RUNNING,
            SmartPausePhysicalNetwork.CELLULAR, false, applicationMatched = true))
        assertTrue(policy.manualOverride)
        policy.desiredState(config, SessionState.RUNNING, SmartPausePhysicalNetwork.TRUSTED_WIFI, false)
        assertTrue(policy.manualOverride)
        policy.desiredState(config, SessionState.RUNNING, SmartPausePhysicalNetwork.CELLULAR, false)
        assertFalse(policy.manualOverride)
        assertEquals(SmartPauseDesiredState.PAUSED, policy.desiredState(config, SessionState.RUNNING,
            SmartPausePhysicalNetwork.CELLULAR, false, applicationMatched = true))
    }
    private val enabled = SmartPauseConfig(true, listOf("192.168.1.0/24"), true)
    private val trustedNetwork = PhysicalNetworkSnapshot(
        generation = 1,
        networkId = 10,
        transport = "wifi",
        ipv4Addresses = listOf("192.168.1.10"),
        dnsServers = emptyList(),
    )
    private val untrustedNetwork = trustedNetwork.copy(
        generation = 2,
        networkId = 11,
        ipv4Addresses = listOf("10.0.0.10"),
    )
    private val cellularNetwork = PhysicalNetworkSnapshot(
        generation = 3,
        networkId = 12,
        transport = "cellular",
        ipv4Addresses = emptyList(),
        dnsServers = emptyList(),
    )

    private fun desired(
        current: String,
        network: SmartPausePhysicalNetwork,
        unknownExhausted: Boolean = false,
        recovering: Boolean = false,
        policy: SmartPausePolicy = SmartPausePolicy(),
        config: SmartPauseConfig = enabled,
    ) = policy.desiredState(
        config = config,
        sessionState = current,
        network = network,
        unknownExhausted = unknownExhausted,
        recovering = recovering,
    )

    @Test
    fun trustedMatcherSupportsExactCidrMultipleAndInvalidRules() {
        assertTrue(TrustedNetworkMatcher.matches("192.168.1.10", "192.168.1.0/24"))
        assertFalse(TrustedNetworkMatcher.matches("192.168.2.10", "192.168.1.0/24"))
        assertTrue(TrustedNetworkMatcher.matches("10.0.0.1", "10.0.0.1"))
        assertTrue(
            TrustedNetworkMatcher.matchesAny(
                listOf("10.1.2.3"),
                listOf("bad", "192.168.0.0/16", "10.0.0.0/8"),
            ),
        )
        assertFalse(TrustedNetworkMatcher.matchesAny(listOf("10.0.0.1"), emptyList()))
        assertFalse(TrustedNetworkMatcher.matches("192.168.1.1", "192.168.1.0/33"))
    }

    @Test
    fun physicalNetworkClassificationRequiresConfirmedTrustedWifi() {
        assertEquals(
            SmartPausePhysicalNetwork.TRUSTED_WIFI,
            classifySmartPauseNetwork(trustedNetwork, enabled.trustedNetworks),
        )
        assertEquals(
            SmartPausePhysicalNetwork.UNTRUSTED_WIFI,
            classifySmartPauseNetwork(untrustedNetwork, enabled.trustedNetworks),
        )
        assertEquals(
            SmartPausePhysicalNetwork.CELLULAR,
            classifySmartPauseNetwork(cellularNetwork, enabled.trustedNetworks),
        )
        assertEquals(
            SmartPausePhysicalNetwork.NO_NETWORK,
            classifySmartPauseNetwork(cellularNetwork.copy(networkId = null), enabled.trustedNetworks),
        )
        assertEquals(
            SmartPausePhysicalNetwork.UNKNOWN,
            classifySmartPauseNetwork(null, enabled.trustedNetworks),
        )
        assertEquals(
            SmartPausePhysicalNetwork.UNKNOWN,
            classifySmartPauseNetwork(
                trustedNetwork.copy(transport = "ethernet"),
                enabled.trustedNetworks,
            ),
        )
    }

    @Test
    fun runningToTrustedWifiPauses() {
        val desired = desired(SessionState.RUNNING, SmartPausePhysicalNetwork.TRUSTED_WIFI)
        assertEquals(SmartPauseDesiredState.PAUSED, desired)
        assertEquals(SmartPauseAction.PAUSE, smartPauseActionFor(SessionState.RUNNING, desired))
    }

    @Test
    fun pausedToCellularStartsEvenWithoutIpv4() {
        val desired = desired(SessionState.PAUSED, SmartPausePhysicalNetwork.CELLULAR)
        assertEquals(SmartPauseDesiredState.RUNNING, desired)
        assertEquals(SmartPauseAction.START, smartPauseActionFor(SessionState.PAUSED, desired))
    }

    @Test
    fun pausedToUntrustedWifiStarts() {
        val desired = desired(SessionState.PAUSED, SmartPausePhysicalNetwork.UNTRUSTED_WIFI)
        assertEquals(SmartPauseDesiredState.RUNNING, desired)
        assertEquals(SmartPauseAction.START, smartPauseActionFor(SessionState.PAUSED, desired))
    }

    @Test
    fun missedCallbackForegroundSnapshotStillStartsPausedSession() {
        val foregroundTruth = classifySmartPauseNetwork(cellularNetwork, enabled.trustedNetworks)
        val desired = desired(SessionState.PAUSED, foregroundTruth)
        assertEquals(SmartPauseAction.START, smartPauseActionFor(SessionState.PAUSED, desired))
    }

    @Test
    fun processRecoveryOnCellularStartsRegardlessOfPausedCheckpoint() {
        val desired = desired(
            current = SessionState.STARTING,
            network = SmartPausePhysicalNetwork.CELLULAR,
            recovering = true,
        )
        assertEquals(SmartPauseDesiredState.RUNNING, desired)
        assertEquals(
            SmartPauseAction.START,
            smartPauseActionFor(SessionState.STARTING, desired, recovering = true),
        )
    }

    @Test
    fun processRecoveryStillOnTrustedWifiRemainsPaused() {
        val desired = desired(
            current = SessionState.STARTING,
            network = SmartPausePhysicalNetwork.TRUSTED_WIFI,
            recovering = true,
        )
        assertEquals(SmartPauseDesiredState.PAUSED, desired)
        assertEquals(
            SmartPauseAction.PAUSE,
            smartPauseActionFor(SessionState.STARTING, desired, recovering = true),
        )
    }

    @Test
    fun unknownRetriesThenCellularStarts() {
        assertEquals(
            SmartPauseDesiredState.RETRY,
            desired(SessionState.PAUSED, SmartPausePhysicalNetwork.UNKNOWN),
        )
        assertEquals(
            SmartPauseDesiredState.RUNNING,
            desired(SessionState.PAUSED, SmartPausePhysicalNetwork.CELLULAR),
        )
    }

    @Test
    fun diagnosticObservesFinalUnknownDecisionWithoutRequiringAnotherRetry() {
        val retries = BoundedRetrySchedule(longArrayOf(500L))
        fun observed(network: SmartPausePhysicalNetwork, current: String, expiredProof: Boolean = false): Boolean {
            val exhausted = retries.nextDelay() == null
            val action = smartPauseActionFor(current, desired(current, network, exhausted))
            return unknownRetryFallback(enabled, network, exhausted, action, false, expiredProof)
        }
        assertFalse(observed(SmartPausePhysicalNetwork.UNKNOWN, SessionState.PAUSED))
        retries.markExecuted()
        assertTrue(observed(SmartPausePhysicalNetwork.UNKNOWN, SessionState.PAUSED))
        assertFalse(observed(SmartPausePhysicalNetwork.CELLULAR, SessionState.PAUSED))
        assertFalse(observed(SmartPausePhysicalNetwork.UNKNOWN, SessionState.RUNNING))
        assertTrue(observed(SmartPausePhysicalNetwork.UNKNOWN, SessionState.RUNNING, expiredProof = true))
        assertFalse(unknownRetryFallback(enabled.copy(enabled = false), SmartPausePhysicalNetwork.UNKNOWN,
            true, SmartPauseAction.START, false, false))
    }

    @Test
    fun repeatedUnknownFailsSafeToRunning() {
        val desired = desired(
            current = SessionState.PAUSED,
            network = SmartPausePhysicalNetwork.UNKNOWN,
            unknownExhausted = true,
        )
        assertEquals(SmartPauseDesiredState.RUNNING, desired)
        assertEquals(SmartPauseAction.START, smartPauseActionFor(SessionState.PAUSED, desired))
    }

    @Test
    fun repeatedRunningReconcileIsIdempotent() {
        assertEquals(
            SmartPauseAction.NO_ACTION,
            smartPauseActionFor(SessionState.RUNNING, SmartPauseDesiredState.RUNNING),
        )
    }

    @Test
    fun repeatedPausedReconcileIsIdempotent() {
        assertEquals(
            SmartPauseAction.NO_ACTION,
            smartPauseActionFor(SessionState.PAUSED, SmartPauseDesiredState.PAUSED),
        )
    }

    @Test
    fun disablingOrClearingRulesStartsPausedSession() {
        assertEquals(
            SmartPauseDesiredState.RUNNING,
            desired(
                SessionState.PAUSED,
                SmartPausePhysicalNetwork.UNKNOWN,
                config = enabled.copy(enabled = false),
            ),
        )
        assertEquals(
            SmartPauseDesiredState.RUNNING,
            desired(
                SessionState.PAUSED,
                SmartPausePhysicalNetwork.UNKNOWN,
                config = enabled.copy(trustedNetworks = emptyList()),
            ),
        )
    }

    @Test
    fun stoppedSessionIsNeverStartedBySmartPausePolicy() {
        assertEquals(
            SmartPauseDesiredState.NO_ACTION,
            desired(SessionState.STOPPED, SmartPausePhysicalNetwork.CELLULAR),
        )
    }

    @Test
    fun manualOverrideSurvivesTrustedEventsAndClearsAfterLeaving() {
        val policy = SmartPausePolicy()
        policy.markManualResume(trusted = true)
        assertEquals(
            SmartPauseDesiredState.RUNNING,
            desired(
                SessionState.RUNNING,
                SmartPausePhysicalNetwork.TRUSTED_WIFI,
                policy = policy,
            ),
        )
        assertTrue(policy.manualOverride)
        desired(
            SessionState.RUNNING,
            SmartPausePhysicalNetwork.CELLULAR,
            policy = policy,
        )
        assertFalse(policy.manualOverride)
        assertEquals(
            SmartPauseDesiredState.PAUSED,
            desired(
                SessionState.RUNNING,
                SmartPausePhysicalNetwork.TRUSTED_WIFI,
                policy = policy,
            ),
        )
    }

    @Test
    fun manualResumeRequiresTrustedWifiNotJustMatchingIp() {
        assertTrue(manualResumeTrusted(PausedResumeSource.USER, trustedNetwork, enabled))
        assertFalse(
            manualResumeTrusted(
                PausedResumeSource.USER,
                trustedNetwork.copy(transport = "ethernet"),
                enabled,
            ),
        )
        assertFalse(manualResumeTrusted(PausedResumeSource.USER, untrustedNetwork, enabled))
        assertFalse(manualResumeTrusted(PausedResumeSource.POLICY, trustedNetwork, enabled))
    }

    @Test
    fun retryScheduleCountsOnlyExecutedRetries() {
        val retries = BoundedRetrySchedule(longArrayOf(500L, 1_500L, 3_000L))
        repeat(4) { assertEquals(500L, retries.nextDelay()) }
        assertEquals(0, retries.executedAttempts)
        retries.markExecuted()
        assertEquals(1_500L, retries.nextDelay())
        retries.markExecuted()
        assertEquals(3_000L, retries.nextDelay())
        retries.markExecuted()
        assertEquals(null, retries.nextDelay())
    }
}
