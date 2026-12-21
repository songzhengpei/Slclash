package com.follow.clash.service

import com.follow.clash.common.AccessControlMode
import com.follow.clash.service.models.AccessControlProps
import com.follow.clash.service.models.ServiceErrorCode
import com.follow.clash.service.models.SessionSnapshot
import com.follow.clash.service.models.SessionState
import com.follow.clash.service.models.VpnOptions
import com.google.gson.Gson
import kotlin.test.*

class VpnReceiptTest {
    private val session = SessionSnapshot(7, SessionState.RUNNING, 9)
    private val options = VpnOptions(
        true, 7892, true, false,
        AccessControlProps(true, AccessControlMode.ACCEPT_SELECTED, listOf("secret.app"), listOf()),
        false, true, listOf("private.test"), "mixed", listOf("192.0.2.0/24"),
    )

    @Test fun proxyChecksOnlyRunWhenEligibleAndCannotAssumeAnUnknownProfile() {
        assertEquals(HttpProxyBranch.OFF, proxyBranch(false, 30) { error("unused") })
        assertEquals(HttpProxyBranch.UNSUPPORTED, proxyBranch(true, 28) { error("unused") })
        assertEquals(HttpProxyBranch.ATTACHED, proxyBranch(true, 29) { false })
        assertEquals(HttpProxyBranch.ASSOCIATED, proxyBranch(true, 34) { true })
        assertEquals(HttpProxyBranch.UNVERIFIED, proxyBranch(true, 34) { null })
    }

    @Test fun sessionIdentityAndEstablishBothRequired() {
        val attempt = VpnReceipt.Attempt(session, options)
        val branch = HttpProxyBranch.ATTACHED
        assertNull(attempt.confirmed(branch, -1, true))
        assertNull(attempt.confirmed(branch, 4, false))
        val ack = assertNotNull(attempt.confirmed(branch, 4, true))
        for (snapshot in listOf(
            session.copy(sessionId = 9), session.copy(startedAt = 11),
            session.copy(state = SessionState.PAUSED), session.copy(state = SessionState.STOPPING),
            SessionSnapshot.stopped(),
        )) assertNull(vpnReadback(snapshot, options, ack)?.get("receipt"))
        val replacement = VpnReceipt.Attempt(session, options).confirmed(branch, 4, true)
        assertNotEquals(ack.forSession(session)?.get("instance"), replacement?.forSession(session)?.get("instance"))
        val proxyOnly = vpnReadback(session, options.copy(enable = false), null)
        assertEquals(false, proxyOnly?.get("enable"))
        assertNull(proxyOnly?.get("mtu"))
        assertNull(proxyOnly?.get("receipt"))
    }

    @Test fun originalBuilderValuesSurviveChangedRequestWithoutExposingTargets() {
        val attempt = VpnReceipt.Attempt(session, options)
        val allowed = mutableListOf<String>()
        attempt.applyApplications("local.app", {
            allowed += it
            if (it == "secret.app") error(it)
        }, { error("unexpected") })
        assertEquals(listOf("secret.app", "local.app"), allowed)
        val ack = attempt.confirmed(HttpProxyBranch.ASSOCIATED, 4, true)
        val updated = options.copy(ipv6 = false, systemProxy = false, stack = "secret.stack")
        val result = assertNotNull(vpnReadback(session, updated, ack))
        assertEquals(false, result["ipv6"])
        assertEquals(false, result["systemProxyRequested"])
        val actual = result["receipt"] as Map<*, *>
        assertEquals(true, actual["ipv6"])
        assertEquals(true, actual["systemProxyRequested"])
        assertEquals(9000, actual["mtu"])
        assertEquals("mixed", actual["stack"])
        assertEquals("associated", actual["proxy"])
        assertEquals(2, actual["routeCount"])
        assertEquals(2, actual["dnsServerCount"])
        assertEquals("allow", actual["accessMode"])
        assertEquals(1, actual["appsAccepted"])
        assertEquals(1, actual["appsSkipped"])
        val encoded = Gson().toJson(result)
        for (sentinel in listOf("private.test", "secret", "192.0.2", "172.19", "fdfe:")) {
            assertFalse(encoded.contains(sentinel))
        }
    }

    @Test fun rejectListSkipsOwnPackageAndDisabledScopeAddsNothing() {
        for (enabled in listOf(false, true)) {
            val access = AccessControlProps(
                enabled, AccessControlMode.REJECT_SELECTED, emptyList(),
                listOf("secret.app", "local.app", "other.app"),
            )
            val attempt = VpnReceipt.Attempt(session, options.copy(accessControlProps = access))
            val rejected = mutableListOf<String>()
            attempt.applyApplications("local.app", { error("unexpected") }) {
                rejected += it
                if (it == "secret.app") error(it)
            }
            assertEquals(if (enabled) listOf("secret.app", "other.app") else emptyList(), rejected)
            val receipt = attempt.confirmed(HttpProxyBranch.ATTACHED, 4, true)?.forSession(session)
            assertEquals(if (enabled) 1 else 0, receipt?.get("appsAccepted"))
            assertEquals(if (enabled) 1 else 0, receipt?.get("appsSkipped"))
            assertEquals(if (enabled) "exclude" else "all", receipt?.get("accessMode"))
        }
    }

    @Test fun stoppedFailuresExposeOnlyTheBoundedCategory() {
        for ((code, name) in mapOf(
            ServiceErrorCode.VPN_ESTABLISH_FAILED to "establish",
            ServiceErrorCode.VPN_REVOKED to "revoked",
            ServiceErrorCode.TUN_START_FAILED to "tun",
            ServiceErrorCode.PROXY_LISTENER_START_FAILED to "listener",
        )) assertEquals(
            mapOf<String, Any>("failure" to name),
            vpnReadback(SessionSnapshot.stopped(code, "secret.app"), null, null),
        )
        assertNull(vpnReadback(SessionSnapshot.stopped("secret"), null, null))
    }
}
