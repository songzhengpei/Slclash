package com.follow.clash.service

import java.net.InetAddress
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

class NetworkObserverTest {
    @Test
    fun temporaryIpv6PrivacyAddressesNormalizeToPrefix() {
        val first = InetAddress.getByName("240e:390:1234:5678:1111:2222:3333:4444")
        val rotated = InetAddress.getByName("240e:390:1234:5678:aaaa:bbbb:cccc:dddd")
        val normalizedFirst = normalizeDialableAddress(first, 64, isTemporary = true)
        val normalizedRotated = normalizeDialableAddress(rotated, 64, isTemporary = true)
        assertEquals(normalizedFirst, normalizedRotated)
        assertEquals("240e:390:1234:5678:0:0:0:0/64", normalizedFirst)
    }

    @Test
    fun stableIpv6AndIpv4KeepExactAddressAndFilterLinkLocal() {
        val stable = InetAddress.getByName("240e:390:1234:5678::1")
        val ipv4 = InetAddress.getByName("192.168.1.42")
        val linkLocal = InetAddress.getByName("fe80::1")
        assertEquals("240e:390:1234:5678:0:0:0:1", normalizeDialableAddress(stable, 64, isTemporary = false))
        assertEquals("192.168.1.42", normalizeDialableAddress(ipv4, 24, isTemporary = false))
        assertNull(normalizeDialableAddress(linkLocal, 64, isTemporary = true))
    }

    @Test
    fun underlyingNetworkModeMapsToExpectedAndroidArrays() {
        assertNull(UnderlyingNetworkMode.FollowSystemDefault.toNetworkArray())
        val offline = UnderlyingNetworkMode.Offline.toNetworkArray()
        assertTrue(offline != null && offline.isEmpty())
    }
}
