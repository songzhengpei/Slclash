package com.follow.clash.service

import com.follow.clash.common.AccessControlMode
import com.follow.clash.service.models.AndroidTunPlan
import com.follow.clash.service.models.ServiceErrorCode
import com.follow.clash.service.models.SessionSnapshot
import com.follow.clash.service.models.SessionState
import com.follow.clash.service.models.VpnOptions
import com.follow.clash.service.models.shouldAttachVpnHttpProxy
import java.util.concurrent.atomic.AtomicLong

internal enum class HttpProxyBranch(val key: String) {
    OFF("off"), UNSUPPORTED("unsupported"), ASSOCIATED("associated"),
    UNVERIFIED("unverified"), ATTACHED("attached"),
}

// A failed profile check still takes the existing conservative skip branch.
internal fun proxyBranch(requested: Boolean, api: Int, associated: () -> Boolean?): HttpProxyBranch {
    if (!requested) return HttpProxyBranch.OFF
    if (api < 29) return HttpProxyBranch.UNSUPPORTED
    val other = associated() ?: return HttpProxyBranch.UNVERIFIED
    return if (shouldAttachVpnHttpProxy(requested, other)) HttpProxyBranch.ATTACHED
        else HttpProxyBranch.ASSOCIATED
}

private fun VpnOptions.summary(plan: AndroidTunPlan?) = buildMap<String, Any> {
    put("enable", enable)
    put("systemProxyRequested", systemProxy)
    put("port", port)
    put("accessControl", accessControlProps.enable)
    put("allowBypass", allowBypass)
    put("ipv6", ipv6)
    put("accessMode", when {
        !accessControlProps.enable -> "all"
        accessControlProps.mode == AccessControlMode.ACCEPT_SELECTED -> "allow"
        else -> "exclude"
    })
    if (stack in setOf("gvisor", "system", "mixed", "mips")) put("stack", stack)
    if (plan != null) {
        put("routeCount", plan.routes.size)
        put("mtu", plan.mtu)
        put("dnsServerCount", plan.dnsServers.size)
    }
}

// Held by the bound VpnService only. Never persist, log, or serialize the
// attempt itself. A process incarnation is independently scoped by fence.epoch.
internal class VpnReceipt private constructor(
    private val sessionId: Long,
    private val startedAt: Long,
    private val safe: Map<String, Any>,
) {
    fun forSession(snapshot: SessionSnapshot): Map<String, Any>? = safe.takeIf {
        sessionId > 0L && snapshot.state == SessionState.RUNNING &&
            snapshot.sessionId == sessionId && snapshot.startedAt == startedAt
    }

    companion object {
        private val generation = AtomicLong()
    }

    class Attempt(
        private val session: SessionSnapshot,
        private val options: VpnOptions,
    ) {
        val plan = AndroidTunPlan(options)
        private var skipped = 0
        private var accepted = 0

        fun applyApplications(
            self: String,
            allow: (String) -> Unit,
            reject: (String) -> Unit,
        ) {
            val access = options.accessControlProps
            if (!access.enable) return
            fun apply(packages: List<String>, add: (String) -> Unit) {
                packages.forEach {
                    if (runCatching { add(it) }.isSuccess) accepted++ else skipped++
                }
            }
            // Count actual Builder operations, including SlClash itself when
            // the VPN is restricted to the allow list. Preserve order.
            when (access.mode) {
                AccessControlMode.ACCEPT_SELECTED -> apply(access.acceptList + self, allow)
                AccessControlMode.REJECT_SELECTED -> apply(access.rejectList - self, reject)
            }
        }

        fun confirmed(proxy: HttpProxyBranch, fd: Int, tunStarted: Boolean): VpnReceipt? {
            if (!options.enable || fd < 0 || !tunStarted) return null
            return VpnReceipt(session.sessionId, session.startedAt, options.summary(plan) + mapOf(
                "sessionId" to session.sessionId, "instance" to generation.incrementAndGet(),
                "established" to true, "tunStarted" to true,
                "proxy" to proxy.key, "appsAccepted" to accepted, "appsSkipped" to skipped,
            ))
        }
    }
}

internal fun vpnReadback(
    snapshot: SessionSnapshot, options: VpnOptions?, receipt: VpnReceipt?,
): Map<String, Any>? {
    if (snapshot.state == SessionState.STOPPED) {
        val code = when (snapshot.lastErrorCode) {
            ServiceErrorCode.VPN_ESTABLISH_FAILED -> "establish"
            ServiceErrorCode.TUN_START_FAILED -> "tun"
            ServiceErrorCode.VPN_REVOKED -> "revoked"
            ServiceErrorCode.PROXY_LISTENER_START_FAILED -> "listener"
            else -> return null
        }
        return mapOf("failure" to code)
    }
    if (snapshot.state != SessionState.RUNNING || options == null) return null
    val plan = if (options.enable) runCatching { AndroidTunPlan(options) }.getOrNull() else null
    val request = options.summary(plan)
    val actual = receipt?.forSession(snapshot) ?: return request
    // A reused session may receive new options without rebuilding the interface.
    return request + ("receipt" to actual)
}
