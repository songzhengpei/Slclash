package com.follow.clash.service.modules

import com.follow.clash.service.PausedResumeSource
import com.follow.clash.service.SmartPauseConfig
import com.follow.clash.service.SmartPausePhysicalNetwork
import com.follow.clash.service.classifySmartPauseNetwork
import com.follow.clash.service.manualResumeTrusted
import kotlinx.coroutines.runBlocking
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class NetworkConnectionRecoveryTest {
    private val wifi = OutboundNetworkPath(1, "wifi", setOf("10.0.0.2"), NetworkValidationState())
    private val cellular = OutboundNetworkPath(
        2, "cellular", setOf("2001:db8::2"), NetworkValidationState(validated = true),
    )

    @Test
    fun validatedCellularCanReplaceWifiWithoutAffectingSmartPauseNetwork() {
        val both = sequenceOf(wifi, cellular)
        assertEquals(cellular, selectOutboundNetwork(both, defaultNetworkId = 999))
        assertEquals(wifi, selectOutboundNetwork(both, defaultNetworkId = wifi.networkId))
        val validatedWifi = wifi.copy(validation = NetworkValidationState(validated = true))
        assertEquals(validatedWifi, selectOutboundNetwork(sequenceOf(cellular, validatedWifi), null))
        val policy = NetworkConnectionRecoveryPolicy()
        val localWifi = network(id = wifi.networkId, outboundNetworkId = wifi.networkId)
        assertNull(policy.observe(localWifi))
        val usingCellular = localWifi.copy(outboundNetworkId = cellular.networkId)
        assertEquals(NetworkConnectionRecoveryReason.NETWORK_CHANGED, policy.observe(usingCellular))
        assertNull(policy.observe(usingCellular))
        assertEquals(NetworkConnectionRecoveryReason.NETWORK_CHANGED, policy.observe(localWifi))
    }

    @Test
    fun outboundPoolTracksPathAndRecoveryRatherThanRepeatedCallbacks() {
        val tracker = OutboundNetworkPathTracker()
        assertFalse(tracker.update(null))
        assertTrue(tracker.update(wifi))
        assertFalse(tracker.update(wifi.copy(validation = NetworkValidationState(validated = true))))
        assertTrue(tracker.update(cellular))
        assertFalse(tracker.update(cellular))
        val newAddress = cellular.copy(addresses = setOf("2001:db8::3"))
        assertTrue(tracker.update(newAddress))
        assertTrue(tracker.update(newAddress.copy(validation = NetworkValidationState(
            validated = true, recoveryRevision = 1,
        ))))
        assertTrue(tracker.update(null))
        assertFalse(tracker.update(null))
        assertTrue(tracker.update(cellular))
    }

    private fun network(
        id: Long = 1,
        addresses: List<String> = listOf("172.16.150.127"),
        validation: NetworkValidationState = NetworkValidationState(),
        outboundNetworkId: Long? = null,
    ) = PhysicalNetworkSnapshot(
        generation = 1,
        networkId = id,
        transport = "wifi",
        ipv4Addresses = addresses,
        dnsServers = listOf("218.2.135.1:53"),
        validation = validation,
        outboundNetworkId = outboundNetworkId,
    )

    private fun NetworkConnectionRecoveryPolicy.observe(
        snapshot: PhysicalNetworkSnapshot?,
    ) = observe(snapshot, closeConnections = true, sessionActive = true)

    private val mobileOnline = network(
        id = 2, addresses = listOf("10.0.0.2"), validation = cellular.validation,
        outboundNetworkId = 2,
    ).copy(
        generation = 59, transport = "cellular",
        outboundAddresses = setOf("10.0.0.2", "2001:db8::2"),
        outboundValidation = cellular.validation,
    )
    private val joiningWifi = network(outboundNetworkId = 2).copy(
        generation = 62, reason = PhysicalNetworkUpdateReason.NETWORK_LINK_PROPERTIES_CHANGED,
        outboundAddresses = mobileOnline.outboundAddresses, outboundValidation = cellular.validation,
    )
    private val wifiOnline = joiningWifi.copy(
        generation = 64, reason = PhysicalNetworkUpdateReason.APP_FOREGROUND,
        validation = NetworkValidationState(validated = true),
        outboundNetworkId = joiningWifi.networkId,
        outboundAddresses = joiningWifi.ipv4Addresses.toSet(),
        outboundValidation = NetworkValidationState(validated = true),
    )

    @Test
    fun wifiArrivalDefersCleanupUntilTheValidatedMobilePathActuallyChanges() {
        val policy = NetworkConnectionRecoveryPolicy()
        assertNull(policy.observe(mobileOnline))
        assertNull(policy.observe(joiningWifi))
        assertNull(policy.observe(joiningWifi.copy(reason = PhysicalNetworkUpdateReason.CONFIG_CHANGE)))
        assertEquals(NetworkConnectionRecoveryReason.NETWORK_CHANGED, policy.observe(wifiOnline))
        assertNull(policy.observe(wifiOnline.copy(generation = 65)))
        // Even an immediate switch back to mobile is a real handover.
        assertEquals(NetworkConnectionRecoveryReason.NETWORK_CHANGED, policy.observe(mobileOnline))
    }

    @Test
    fun joiningWifiCannotMaskAnIndependentLanChangeOrAnOutboundRecovery() {
        val policy = NetworkConnectionRecoveryPolicy()
        assertNull(policy.observe(mobileOnline))
        assertNull(policy.observe(joiningWifi))
        val lan = joiningWifi.copy(networkId = 3)
        assertEquals(NetworkConnectionRecoveryReason.NETWORK_CHANGED, policy.observe(lan))
        assertEquals(NetworkConnectionRecoveryReason.ADDRESS_CHANGED,
            policy.observe(lan.copy(ipv4Addresses = listOf("192.168.1.3"))))

        policy.reset()
        assertNull(policy.observe(mobileOnline))
        assertNull(policy.observe(null))
        assertEquals(NetworkConnectionRecoveryReason.NETWORK_CHANGED, policy.observe(joiningWifi))
        assertNull(policy.observe(joiningWifi))

        policy.reset()
        assertNull(policy.observe(mobileOnline))
        val renewed = joiningWifi.copy(outboundAddresses = setOf("2001:db8::3"))
        assertEquals(NetworkConnectionRecoveryReason.ADDRESS_CHANGED, policy.observe(renewed))
        assertNull(policy.observe(renewed))
    }

    @Test
    fun deferredWifiHandoverIsConsumedWhileDisabledOrStopped() {
        for ((enabled, active) in listOf(false to true, true to false)) {
            val policy = NetworkConnectionRecoveryPolicy()
            assertNull(policy.observe(mobileOnline))
            assertNull(policy.observe(joiningWifi))
            assertNull(policy.observe(wifiOnline, closeConnections = enabled, sessionActive = active))
            assertNull(policy.observe(wifiOnline))
        }
    }

    @Test
    fun initialValidationAndRepeatedCapabilitiesDoNotDisconnectTraffic() {
        val tracker = NetworkValidationTracker()
        val policy = NetworkConnectionRecoveryPolicy()
        assertNull(policy.observe(network(validation = tracker.state)))
        repeat(5) {
            tracker.update(validated = true, captivePortal = false)
            assertNull(policy.observe(network(validation = tracker.state)))
        }
        assertEquals(0L, tracker.state.recoveryRevision)
    }

    @Test
    fun portalAuthenticationWithSameNetworkAddressAndDnsRecoversExactlyOnce() {
        val tracker = NetworkValidationTracker()
        val policy = NetworkConnectionRecoveryPolicy()
        tracker.update(validated = false, captivePortal = true)
        assertNull(policy.observe(network(validation = tracker.state)))
        tracker.update(validated = false, captivePortal = false)
        assertNull(policy.observe(network(validation = tracker.state)))
        tracker.update(validated = true, captivePortal = false)
        assertEquals(NetworkConnectionRecoveryReason.CAPTIVE_PORTAL_AUTHENTICATED,
            policy.observe(network(validation = tracker.state)))
        repeat(5) {
            tracker.update(validated = true, captivePortal = false)
            assertNull(policy.observe(network(validation = tracker.state)))
        }
        assertEquals(1L, tracker.state.recoveryRevision)
    }

    @Test
    fun recoverySurvivesCoalescedPortalAndValidationLossSnapshots() {
        val tracker = NetworkValidationTracker()
        val policy = NetworkConnectionRecoveryPolicy()
        tracker.update(validated = true, captivePortal = false)
        assertNull(policy.observe(network(validation = tracker.state)))
        // Neither intermediate event reaches RemoteService before the final snapshot.
        tracker.update(validated = false, captivePortal = true)
        tracker.update(validated = true, captivePortal = false)
        assertEquals(NetworkConnectionRecoveryReason.CAPTIVE_PORTAL_AUTHENTICATED,
            policy.observe(network(validation = tracker.state)))
        tracker.update(validated = false, captivePortal = false)
        tracker.update(validated = true, captivePortal = false)
        assertEquals(NetworkConnectionRecoveryReason.VALIDATION_RESTORED,
            policy.observe(network(validation = tracker.state)))
        assertNull(policy.observe(network(validation = tracker.state)))
    }

    @Test
    fun portalStateMustClearBeforeRecoveryEvenIfValidatedIsAlsoReported() {
        val tracker = NetworkValidationTracker()
        tracker.update(validated = false, captivePortal = true)
        tracker.update(validated = true, captivePortal = true)
        assertEquals(0L, tracker.state.recoveryRevision)
        tracker.update(validated = true, captivePortal = false)
        assertEquals(1L, tracker.state.recoveryRevision)
        assertEquals(NetworkConnectionRecoveryReason.CAPTIVE_PORTAL_AUTHENTICATED,
            tracker.state.recoveryReason)
    }

    @Test
    fun aRecoveredThenUnavailableNetworkDoesNotReplayCleanupWhileStillInPortal() {
        val tracker = NetworkValidationTracker()
        val policy = NetworkConnectionRecoveryPolicy()
        tracker.update(validated = true, captivePortal = false)
        policy.observe(network(validation = tracker.state))
        // The consumer sees only the final portal snapshot, after an entire recovery cycle.
        tracker.update(validated = false, captivePortal = false)
        tracker.update(validated = true, captivePortal = false)
        tracker.update(validated = false, captivePortal = true)
        assertNull(policy.observe(network(validation = tracker.state)))
        tracker.update(validated = true, captivePortal = false)
        assertEquals(NetworkConnectionRecoveryReason.CAPTIVE_PORTAL_AUTHENTICATED,
            policy.observe(network(validation = tracker.state)))
        assertNull(policy.observe(network(validation = tracker.state)))
    }

    @Test
    fun losingValidationOnlyRecoversWhenInternetReturns() {
        val tracker = NetworkValidationTracker()
        val policy = NetworkConnectionRecoveryPolicy()
        tracker.update(validated = true, captivePortal = false)
        policy.observe(network(validation = tracker.state))
        repeat(3) {
            tracker.update(validated = false, captivePortal = false)
            assertNull(policy.observe(network(validation = tracker.state)))
        }
        tracker.update(validated = true, captivePortal = false)
        assertEquals(NetworkConnectionRecoveryReason.VALIDATION_RESTORED,
            policy.observe(network(validation = tracker.state)))
        assertNull(policy.observe(network(validation = tracker.state)))
    }

    @Test
    fun localTrustedNetworkRemainsKnownWithoutInternetValidation() {
        val policy = NetworkConnectionRecoveryPolicy()
        val local = network(addresses = listOf("192.168.100.10"))
        assertTrue(local.isKnown)
        assertFalse(local.validation.validated)
        repeat(3) { assertNull(policy.observe(local)) }
    }

    @Test
    fun wifiToCellularAndBackStillCloseOncePerHandover() {
        val policy = NetworkConnectionRecoveryPolicy()
        assertNull(policy.observe(network()))
        val cellular = network(id = 2, addresses = listOf("10.0.0.2")).copy(transport = "cellular")
        assertEquals(NetworkConnectionRecoveryReason.NETWORK_CHANGED, policy.observe(cellular))
        assertNull(policy.observe(cellular))
        assertEquals(NetworkConnectionRecoveryReason.NETWORK_CHANGED, policy.observe(network()))
        assertNull(policy.observe(network()))
    }

    @Test
    fun sameCellularNetworkWithNewAddressRecovers() {
        val policy = NetworkConnectionRecoveryPolicy()
        policy.observe(network(addresses = listOf("10.0.0.2")).copy(transport = "cellular"))
        val renewed = network(addresses = listOf("10.0.0.3")).copy(transport = "cellular")
        assertEquals(NetworkConnectionRecoveryReason.ADDRESS_CHANGED, policy.observe(renewed))
        assertNull(policy.observe(renewed))
    }

    @Test
    fun addressOrderDuplicatesAndUnrelatedSnapshotChangesDoNotDisconnect() {
        val policy = NetworkConnectionRecoveryPolicy()
        policy.observe(network(addresses = listOf("10.0.0.2", "10.0.0.3")))
        assertNull(policy.observe(network(addresses = listOf("10.0.0.3", "10.0.0.2", "10.0.0.2"))
            .copy(generation = 50, timestamp = 999, reason = PhysicalNetworkUpdateReason.APP_FOREGROUND)))
    }

    @Test
    fun temporaryUnknownNetworkRecoversOnceEvenWhenHandleStaysTheSame() {
        val policy = NetworkConnectionRecoveryPolicy()
        policy.observe(network())
        assertNull(policy.observe(null))
        assertNull(policy.observe(network(addresses = emptyList())))
        assertEquals(NetworkConnectionRecoveryReason.NETWORK_RESTORED, policy.observe(network()))
        assertNull(policy.observe(network()))
    }

    @Test
    fun disabledSettingAndInactiveSessionConsumeChangesWithoutClosingLater() {
        for ((enabled, active) in listOf(false to true, true to false)) {
            val policy = NetworkConnectionRecoveryPolicy()
            policy.observe(network())
            val changed = network(id = 2)
            assertNull(policy.observe(changed, closeConnections = enabled, sessionActive = active))
            assertNull(policy.observe(changed))
        }
    }

    @Test
    fun disabledSettingAlsoConsumesPortalRecovery() {
        val tracker = NetworkValidationTracker()
        val policy = NetworkConnectionRecoveryPolicy()
        tracker.update(validated = false, captivePortal = true)
        policy.observe(network(validation = tracker.state))
        tracker.update(validated = true, captivePortal = false)
        val recovered = network(validation = tracker.state)
        assertNull(policy.observe(recovered, closeConnections = false, sessionActive = true))
        assertNull(policy.observe(recovered))
    }

    @Test
    fun newNetworkAndValidationRecoveryInSameSnapshotCauseOnlyOneCleanup() {
        val policy = NetworkConnectionRecoveryPolicy()
        policy.observe(network())
        val tracker = NetworkValidationTracker()
        tracker.update(validated = false, captivePortal = true)
        tracker.update(validated = true, captivePortal = false)
        val next = network(id = 2, validation = tracker.state)
        assertEquals(NetworkConnectionRecoveryReason.NETWORK_CHANGED, policy.observe(next))
        assertNull(policy.observe(next))
    }

    private fun ipv6(id: Long) = network(id, emptyList(), outboundNetworkId = id)
        .copy(outboundAddresses = setOf("2001:db8::$id"))

    @Test
    fun ipv6HandoversCleanUpOnceWithoutClaimingIpv4Trust() {
        val policy = NetworkConnectionRecoveryPolicy()
        val trusted = network()
        val config = SmartPauseConfig(true, trusted.ipv4Addresses)
        assertTrue(manualResumeTrusted(PausedResumeSource.USER, trusted, config))
        assertNull(policy.observe(trusted))
        for (next in listOf(ipv6(2), ipv6(3))) {
            assertFalse(next.isKnown)
            assertEquals(SmartPausePhysicalNetwork.UNKNOWN,
                classifySmartPauseNetwork(next, config.trustedNetworks))
            assertFalse(manualResumeTrusted(PausedResumeSource.USER, next, config))
            assertEquals(NetworkConnectionRecoveryReason.NETWORK_CHANGED, policy.observe(next))
            assertNull(policy.observe(next))
        }
        assertEquals(NetworkConnectionRecoveryReason.NETWORK_CHANGED, policy.observe(trusted))
        assertNull(policy.observe(trusted))
    }

    @Test
    fun unknownHandleWaitsForConfirmedIpv6AndRecoveryIsConsumedOnce() {
        val policy = NetworkConnectionRecoveryPolicy()
        val unknown = network(2, emptyList())
        val path = ipv6(2)
        assertNull(policy.observe(unknown))
        assertNull(policy.observe(path))
        assertNull(policy.observe(unknown))
        assertNull(policy.observe(null))
        assertEquals(NetworkConnectionRecoveryReason.NETWORK_RESTORED, policy.observe(path))
        assertNull(policy.observe(path))
        val renewed = path.copy(outboundAddresses = setOf("2001:db8::4"))
        assertEquals(NetworkConnectionRecoveryReason.ADDRESS_CHANGED, policy.observe(renewed))
        assertNull(policy.observe(renewed))
    }

    @Test
    fun fixedLocalWifiDoesNotHideAnIpv6OutboundRecovery() {
        val policy = NetworkConnectionRecoveryPolicy()
        val tracker = NetworkValidationTracker()
        val wifiWithCellular = network(outboundNetworkId = 2)
            .copy(outboundAddresses = ipv6(2).outboundAddresses)
        tracker.update(validated = true, captivePortal = false)
        assertNull(policy.observe(wifiWithCellular.copy(outboundValidation = tracker.state)))
        tracker.update(validated = false, captivePortal = false)
        tracker.update(validated = true, captivePortal = false)
        val recovered = wifiWithCellular.copy(outboundValidation = tracker.state)
        assertEquals(NetworkConnectionRecoveryReason.VALIDATION_RESTORED, policy.observe(recovered))
        assertNull(policy.observe(recovered))
    }

    @Test
    fun localOnlyWifiSurvivingAnOutboundGapDoesNotHideTheNextCellularPath() {
        val policy = NetworkConnectionRecoveryPolicy()
        val lan = network()
        val first = lan.copy(outboundNetworkId = 2, outboundAddresses = ipv6(2).outboundAddresses)
        val next = lan.copy(outboundNetworkId = 3, outboundAddresses = ipv6(3).outboundAddresses)
        assertNull(policy.observe(first))
        repeat(2) { assertNull(policy.observe(lan)) }
        assertEquals(NetworkConnectionRecoveryReason.NETWORK_CHANGED, policy.observe(next))
        assertNull(policy.observe(next))
    }

    @Test
    fun disabledOrInactiveIpv6HandoverIsNotReplayed() {
        for ((enabled, active) in listOf(false to true, true to false)) {
            val policy = NetworkConnectionRecoveryPolicy()
            assertNull(policy.observe(ipv6(2)))
            assertNull(policy.observe(ipv6(3), closeConnections = enabled, sessionActive = active))
            assertNull(policy.observe(ipv6(3)))
        }
    }

    @Test
    fun recreatedServiceDoesNotReplayTrustOrAcceptLatePublications() = runBlocking {
        val old = PhysicalNetworkControlPlane()
        val trusted = network()
        var received: PhysicalNetworkSnapshot? = null
        old.attach { received = it }
        old.setRefresher { trusted }
        old.publish(trusted)
        assertEquals(trusted, received)
        old.detach()
        received = null
        assertNull(old.refresh())
        val current = PhysicalNetworkControlPlane()
        current.attach { received = it }
        assertNull(current.refresh())
        val fresh = network(2, listOf("192.168.1.2"))
        current.setRefresher { fresh }
        old.publish(trusted)
        old.setRefresher(null)
        assertNull(received)
        assertEquals(fresh, current.refresh())
        current.publish(fresh)
        assertEquals(fresh, received)
        assertEquals(SmartPausePhysicalNetwork.UNTRUSTED_WIFI,
            classifySmartPauseNetwork(received, trusted.ipv4Addresses))
        current.detach()
        received = null
        current.attach { received = it }
        assertNull(received)
    }

    @Test
    fun stoppingSessionClearsTheRecoveryBaseline() {
        val policy = NetworkConnectionRecoveryPolicy()
        policy.observe(network())
        policy.observe(null)
        policy.reset()
        assertNull(policy.observe(network(id = 2)))
    }
}
