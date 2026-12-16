package com.follow.clash.service.models

import com.follow.clash.common.AccessControlMode
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

class AndroidTunPlanTest {
    private fun options(ipv6: Boolean) = VpnOptions(
        enable = true, port = 7890, ipv6 = ipv6, dnsHijacking = false,
        accessControlProps = AccessControlProps(false, AccessControlMode.REJECT_SELECTED, emptyList(), emptyList()),
        allowBypass = true, systemProxy = false, bypassDomain = emptyList(),
        stack = "mixed", routeAddress = emptyList(),
    )

    @Test fun ipv4CaptureUsesTheSameInterfaceForBuilderAndCore() {
        val plan = AndroidTunPlan(options(false))
        assertEquals(9000, plan.mtu)
        assertEquals("mixed", plan.stack)
        assertEquals("172.19.0.1/30", plan.address)
        assertEquals(listOf("172.19.0.1/30".toCIDR()), plan.addresses)
        assertEquals(listOf("0.0.0.0/0".toCIDR()), plan.routes)
        assertEquals(listOf("172.19.0.2"), plan.dnsServers)
        assertEquals("0.0.0.0,172.19.0.2", plan.dns)
    }

    @Test fun dualCaptureHasBothDnsFamiliesRegardlessOfLegacyFlag() {
        for (legacy in listOf(false, true)) {
            val plan = AndroidTunPlan(options(true).copy(dnsHijacking = legacy, stack = "gvisor"))
            assertEquals(9000, plan.mtu)
            assertEquals("gvisor", plan.stack)
            assertEquals("172.19.0.1/30,fdfe:dcba:9876::1/126", plan.address)
            assertEquals(listOf("172.19.0.1/30".toCIDR(), "fdfe:dcba:9876::1/126".toCIDR()), plan.addresses)
            assertEquals(listOf("0.0.0.0/0".toCIDR(), "::/0".toCIDR()), plan.routes)
            assertEquals(listOf("172.19.0.2", "fdfe:dcba:9876::2"), plan.dnsServers)
            assertEquals("0.0.0.0,172.19.0.2,::,fdfe:dcba:9876::2", plan.dns)
        }
    }

    @Test fun routesAreScopedByCapturedFamilyWithIndependentDefaults() {
        val v4 = "192.0.2.0/24"
        val v6 = "2001:db8::/32"
        fun routes(ipv6: Boolean, vararg requested: String) =
            AndroidTunPlan(options(ipv6).copy(routeAddress = requested.toList())).routes
        assertEquals(listOf(v4.toCIDR()), routes(false, v4, v6))
        assertEquals(listOf(v4.toCIDR(), v6.toCIDR()), routes(true, v6, v4))
        assertEquals(listOf(v4.toCIDR(), "::/0".toCIDR()), routes(true, v4))
        assertEquals(listOf("0.0.0.0/0".toCIDR(), v6.toCIDR()), routes(true, v6))
        assertFailsWith<IllegalArgumentException> { routes(true, v4, "::/129") }
    }
}
