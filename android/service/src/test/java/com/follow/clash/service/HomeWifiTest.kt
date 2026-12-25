package com.follow.clash.service

import java.net.Inet4Address
import java.net.InetAddress
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import kotlin.test.assertNull

class HomeWifiTest {
    private fun wifi(
        ssid: String? = "\"家里的 Wi-Fi\"",
        gateway: String = "192.168.100.1",
        address: String = "192.168.100.208",
        prefix: Int = 24,
    ) = WifiIdentity.from(
        ssid, InetAddress.getByName(address) as Inet4Address,
        InetAddress.getByName(gateway) as Inet4Address, prefix,
    )

    @Test fun identityFollowsDhcpButNeverRebinds() {
        val saved = wifi()!!
        assertEquals("192.168.100.1/24|家里的 Wi-Fi", saved.key)
        assertEquals(saved, wifi(address = "192.168.100.12"))
        assertNotEquals(saved, wifi("\"家里的 Wi-fi\""))
        assertNotEquals(saved, wifi(gateway = "192.168.100.254"))
        assertNotEquals(saved, wifi(prefix = 23))
    }

    @Test fun rejectsMissingNamesAndUnusableRoutes() {
        for (ssid in listOf(null, "<unknown ssid>", "\"\"", "\"<unknown ssid>\"", "deadbeef", "\"a\nb\"")) {
            assertNull(wifi(ssid))
        }
        assertNull(wifi(gateway = "192.168.101.1"))
        assertNull(wifi(gateway = "192.168.100.208"))
        assertNull(wifi(address = "100.64.0.10", gateway = "100.64.0.1"))
        assertNull(wifi(prefix = 8))
        assertNull(wifi(prefix = 32))
    }
}
