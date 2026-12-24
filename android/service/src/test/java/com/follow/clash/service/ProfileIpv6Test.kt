package com.follow.clash.service

import com.follow.clash.common.AccessControlMode
import com.follow.clash.service.models.AccessControlProps
import com.follow.clash.service.models.VpnOptions
import kotlinx.coroutines.runBlocking
import kotlin.test.*

class ProfileIpv6Test {
    private val original = VpnOptions(
        true, 7892, false, false,
        AccessControlProps(false, AccessControlMode.ACCEPT_SELECTED, emptyList(), emptyList()),
        false, true, listOf("private.test"), "mixed", listOf("0.0.0.0/0"),
    )

    @Test fun homeRoutesTravelWithTheSameInterfaceTransaction() = runBlocking {
        val calls = mutableListOf<VpnOptions>()
        val target = original.copy(routeAddress = listOf("1.0.0.0/8", "192.168.50.0/24"))
        val data = """{"ipv6":false,"routes":["1.0.0.0/8","192.168.50.0/24"]}"""
        assertFalse(publishProfileWithIpv6(
            original, data, { calls.add(it) }, { false }, { fail() },
        ))
        assertEquals(listOf(target, original), calls)
        assertTrue(publishProfileWithIpv6(
            target, data, { fail() }, { true }, { fail() },
        ))
        assertTrue(publishProfileWithIpv6(
            target, """{"ipv6":false,"routes":[]}""", { it.routeAddress.isEmpty() },
            { true }, { fail() },
        ))
    }

    @Test fun switchesOnlyIpv6BeforePublishing() = runBlocking {
        for (target in listOf(true, false)) {
            val calls = mutableListOf<VpnOptions>()
            val previous = original.copy(ipv6 = !target)
            assertTrue(publishProfileWithIpv6(
                previous, target.toString(), { calls.add(it) },
                { calls == listOf(previous.copy(ipv6 = target)) }, { fail() },
            ))
        }
    }

    @Test fun unchangedDisabledAndLegacyDoNotRebuild() = runBlocking {
        for ((options, data) in listOf(
            original to "false", original to "{}", original to "null", original.copy(enable = false) to "true",
        )) {
            assertTrue(publishProfileWithIpv6(options, data, { fail() }, { true }, { fail() }))
        }
    }

    @Test fun failureNeverPublishesAndFailedPublicationRestoresPreviousOptions() = runBlocking {
        assertFalse(publishProfileWithIpv6(original, "true", { false }, { fail() }, { fail() }))
        for (restore in listOf(true, false)) {
            var isolated = false
            val calls = mutableListOf<VpnOptions>()
            assertFalse(publishProfileWithIpv6(
                original, "true", { calls.add(it); it.ipv6 || restore }, { false }, { isolated = true },
            ))
            assertEquals(listOf(original.copy(ipv6 = true), original), calls)
            assertEquals(!restore, isolated)
        }
    }
}
