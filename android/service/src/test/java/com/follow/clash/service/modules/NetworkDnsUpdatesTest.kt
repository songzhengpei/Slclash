package com.follow.clash.service.modules

import java.net.Inet6Address
import java.net.InetAddress
import java.util.concurrent.ConcurrentLinkedQueue
import java.util.concurrent.CountDownLatch
import kotlin.concurrent.thread
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class NetworkDnsUpdatesTest {
    private val wifi = OutboundNetworkPath(1, "wifi", setOf("192.0.2.2"), NetworkValidationState())
    private val mobile = OutboundNetworkPath(
        2, "cellular", setOf("2001:db8::2"), NetworkValidationState(validated = true),
    )
    private val wifiDns = "192.0.2.53:53"
    private val mobileDns = "[2001:db8:0:0:0:0:0:53]:53"

    @Test fun missingRefreshCannotEraseAnUnpublishedLinkCallback() {
        val address = InetAddress.getByName("192.0.2.2")
        val replacement = InetAddress.getByName("192.0.2.54")
        for (servers in listOf(emptyList(), listOf(replacement))) {
            val updates = NetworkDnsUpdates()
            val link = NetworkInfo()
            val generation = NetworkUpdateGeneration()
            fun publish() = updates.update(
                wifi.copy(addresses = link.outboundAddresses), 1,
                link.dnsList?.map { it.asSocketAddressText(53) },
            )
            link.observeLink(listOf(InetAddress.getByName("192.0.2.53")), listOf(address))
            assertEquals(NetworkDnsUpdate(wifiDns, true), publish())
            val callback = generation.next()
            val refresh = generation.next()
            link.observeLink(servers, listOf(address))
            assertFalse(generation.isCurrent(callback))
            link.observeLink(null, emptyList())
            assertTrue(generation.isCurrent(refresh))
            assertTrue(link.ipv4List.isEmpty())
            assertEquals(wifi.addresses, link.outboundAddresses)
            assertEquals(NetworkDnsUpdate(if (servers.isEmpty()) "" else "192.0.2.54:53", false), publish())
            link.observeLink(null, emptyList())
            assertNull(publish())
        }
    }

    @Test fun unknownRefreshOfANewOrReusedHandleHasNoOldLinkEvidence() {
        val updates = NetworkDnsUpdates()
        val first = NetworkInfo()
        first.observeLink(null, emptyList())
        assertNull(first.dnsList)
        assertNull(updates.update(null, 1, null))
        first.observeLink(listOf(InetAddress.getByName("192.0.2.53")), listOf(InetAddress.getByName("192.0.2.2")))
        first.observeLink(null, emptyList())
        assertEquals(NetworkDnsUpdate(wifiDns, true),
            updates.update(wifi, 1, first.dnsList?.map { it.asSocketAddressText(53) }))
        updates.lost(1)
        val next = NetworkInfo()
        next.observeLink(null, emptyList())
        assertNull(next.dnsList)
        assertTrue(next.outboundAddresses.isEmpty())
        assertEquals(NetworkDnsUpdate("", true), updates.update(null, 1, null))
    }

    @Test fun unknownThenEmptyThenReadyAndReconnectAreDistinct() {
        val updates = NetworkDnsUpdates()
        assertNull(updates.update(null, null, null))
        assertEquals(NetworkDnsUpdate(wifiDns, true), updates.update(wifi, 1, listOf(wifiDns)))
        assertNull(updates.update(wifi, 1, null))
        assertEquals(NetworkDnsUpdate(null, true), updates.update(mobile, 2, null))
        assertEquals(1, updates.serverCount)
        assertNull(updates.update(mobile, 2, null))
        assertEquals(NetworkDnsUpdate("", false), updates.update(mobile, 2, emptyList()))
        assertEquals(0, updates.serverCount)
        repeat(4) { assertNull(updates.update(mobile, 2, emptyList())) }
        assertEquals(NetworkDnsUpdate(mobileDns, false), updates.update(mobile, 2, listOf(mobileDns)))
        updates.lost(2)
        assertEquals(NetworkDnsUpdate("", true), updates.update(null, null, null))
        assertNull(updates.update(null, null, null))
        assertEquals(NetworkDnsUpdate(mobileDns, true), updates.update(mobile, 2, listOf(mobileDns)))
        assertEquals(NetworkDnsUpdate(wifiDns, true), updates.update(wifi, 1, listOf(wifiDns)))
    }

    @Test fun firstConfirmedEmptyIsAnExplicitReplacementEvenWithoutAnAddress() {
        val updates = NetworkDnsUpdates()
        assertNull(updates.update(null, 1, null))
        assertEquals(NetworkDnsUpdate("", false), updates.update(null, 1, emptyList()))
        assertNull(updates.update(null, 1, null))
        assertEquals(NetworkDnsUpdate(null, true), updates.update(wifi, 1, emptyList()))
        assertNull(updates.update(wifi, 1, emptyList()))
    }

    @Test fun lostDnsOwnerIsRetiredEvenIfNewLinkPropertiesAreStillUnknown() {
        val updates = NetworkDnsUpdates()
        updates.update(wifi, 1, listOf(wifiDns))
        updates.update(mobile, 2, null)
        updates.lost(8)
        assertNull(updates.update(mobile, 2, null))
        updates.lost(1)
        assertEquals(NetworkDnsUpdate("", false), updates.update(mobile, 2, null))
        assertNull(updates.update(mobile, 2, emptyList()))
    }

    @Test fun identicalAddressesTransferOwnershipAndLateLossCannotClearTheNewNetwork() {
        val updates = NetworkDnsUpdates()
        updates.update(wifi, 1, listOf(wifiDns))
        val dual = mobile.copy(addresses = mobile.addresses + "198.51.100.2")
        assertEquals(NetworkDnsUpdate(null, true), updates.update(dual, 2, listOf(wifiDns)))
        updates.lost(1)
        assertNull(updates.update(dual, 2, null))
        assertNull(updates.update(dual, 2, listOf(wifiDns, "", wifiDns)))
        assertEquals(NetworkDnsUpdate("$mobileDns,$wifiDns", false),
            updates.update(dual, 2, listOf(mobileDns, wifiDns, mobileDns)))
        // A lost+available pair can be coalesced into a single publication.
        updates.lost(2)
        assertEquals(NetworkDnsUpdate(null, true), updates.update(dual, 2, listOf(mobileDns, wifiDns)))
        assertNull(updates.update(dual, 2, listOf(mobileDns, wifiDns)))
    }

    @Test fun portalRecoveryAdvancesOnceEvenIfDnsAndValidationChangeTogether() {
        val updates = NetworkDnsUpdates()
        val validation = NetworkValidationTracker()
        fun sample(servers: List<String>) = updates.update(wifi.copy(validation = validation.state), 1, servers)
        sample(listOf(wifiDns))
        validation.update(validated = false, captivePortal = true)
        assertEquals(NetworkDnsUpdate("", false), sample(emptyList()))
        assertNull(sample(emptyList()))
        validation.update(validated = true, captivePortal = false)
        assertEquals(NetworkDnsUpdate(wifiDns, true), sample(listOf(wifiDns)))
        repeat(3) {
            validation.update(validated = true, captivePortal = false)
            assertNull(sample(listOf(wifiDns)))
        }
    }

    @Test fun ipv6OnlyUsesScopedServersWithoutGrantingIpv4Trust() {
        val ipv6 = InetAddress.getByName("2001:db8::53")
        assertEquals(mobileDns, ipv6.asSocketAddressText(53))
        val linkLocal = Inet6Address.getByAddress(null, InetAddress.getByName("fe80::1").address, 4)
        val servers = listOf(ipv6, linkLocal).map { it.asSocketAddressText(53) }
        assertEquals("[fe80:0:0:0:0:0:0:1%4]:53", servers.last())
        val chosen = selectOutboundNetwork(sequenceOf(wifi, mobile), null)
        assertEquals(mobile, chosen)
        val snapshot = PhysicalNetworkSnapshot(1, 2, "cellular", emptyList(), servers)
        assertFalse(snapshot.isKnown)
        assertEquals(NetworkDnsUpdate(servers.joinToString(","), true),
            NetworkDnsUpdates().update(chosen, 2, servers))
    }

    @Test fun runtimeStopAndUninstallForgetTheLastAppliedServers() {
        val updates = NetworkDnsUpdates()
        repeat(2) {
            assertEquals(NetworkDnsUpdate(wifiDns, true), updates.update(wifi, 1, listOf(wifiDns)))
            updates.lost(1)
            assertEquals(NetworkDnsUpdate("", true), updates.deactivate())
            assertEquals(0, updates.serverCount)
            assertNull(updates.update(null, null, null))
        }
    }

    @Test fun refreshAndCallbackTicketsAreEnqueuedInGenerationOrder() {
        val generation = NetworkUpdateGeneration()
        val issued = ConcurrentLinkedQueue<Long>()
        val start = CountDownLatch(1)
        val writers = List(4) {
            thread {
                start.await()
                repeat(50) {
                    generation.enqueue { ticket ->
                        Thread.yield()
                        issued.add(ticket)
                    }
                }
            }
        }
        start.countDown()
        writers.forEach { it.join() }
        assertEquals((1L..200L).toList(), issued.toList())
        assertTrue(generation.isCurrent(issued.last()))
        assertEquals(1, issued.count(generation::isCurrent))
    }
}
