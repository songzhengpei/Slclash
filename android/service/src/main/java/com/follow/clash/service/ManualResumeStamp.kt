package com.follow.clash.service

import com.follow.clash.service.models.SessionSnapshot
import com.follow.clash.service.models.SessionState
import com.follow.clash.service.modules.PhysicalNetworkSnapshot
import java.security.MessageDigest

internal enum class ResumeContinuity { CONTINUED, WAITING, UNPROVEN }

internal fun resumeContinuity(
    proof: ManualResumeStamp?,
    current: ManualResumeStamp?,
    awaitingNetwork: Boolean,
): ResumeContinuity = when {
    proof?.continues(current) == true -> ResumeContinuity.CONTINUED
    proof?.wifi != null && awaitingNetwork -> ResumeContinuity.WAITING
    else -> ResumeContinuity.UNPROVEN
}

// Evaluate before desiredState so a conflated network/app update can replace
// one match with another without ever delivering an intermediate clear.
internal fun SmartPausePolicy.recheckManualResume(
    previous: ManualResumeStamp?,
    observed: ManualResumeStamp?,
    awaitingNetwork: Boolean,
): ResumeContinuity {
    val decision = resumeContinuity(previous, observed, awaitingNetwork)
    if (decision != ResumeContinuity.WAITING) {
        markManualResume(decision == ResumeContinuity.CONTINUED)
    }
    return decision
}

// A Network handle is meaningful only within one boot. The application token
// represents an uninterrupted hold reconstructed from usage events.
internal data class ManualResumeStamp(
    val scope: String,
    val wifi: String?,
    val application: String?,
) {
    fun continues(next: ManualResumeStamp?): Boolean =
        next != null && scope == next.scope &&
            ((wifi != null && wifi == next.wifi) ||
                (application != null && application == next.application))

    fun rebindLive(
        session: SessionSnapshot,
        previous: String,
        next: String?,
        config: SmartPauseConfig,
        boot: Int,
    ): ManualResumeStamp? {
        if (session.state != SessionState.RUNNING || !config.enabled ||
            !runtime.matches(previous) || next == null || !runtime.matches(next) ||
            scope != scopeFor(session, previous, config, boot)
        ) return null
        return copy(scope = scopeFor(session, next, config, boot))
    }

    companion object {
        private val runtime = Regex("""[0-9]+:[0-9a-f]{32}:[0-9a-f]{64}:[0-9a-f]{64}""")

        private fun hash(data: String) = MessageDigest.getInstance("SHA-256")
            .digest(data.toByteArray()).joinToString("") { "%02x".format(it) }

        private fun scopeFor(
            session: SessionSnapshot, version: String, config: SmartPauseConfig, boot: Int,
        ) = hash(
            "$boot:${session.sessionId}:${session.startedAt}:${version.substringBeforeLast(':')}:" +
                config.trustedNetworks.toSortedSet() + ":" + config.triggerApplications.toSortedSet(),
        )

        fun capture(
            session: SessionSnapshot,
            version: String?,
            config: SmartPauseConfig,
            boot: Int,
            network: PhysicalNetworkSnapshot?,
            appSince: Long?,
        ): ManualResumeStamp? {
            if (!config.enabled || boot < 0 || version == null || !runtime.matches(version) ||
                session.sessionId <= 0 || session.startedAt <= 0
            ) return null
            val wifi = network?.takeIf {
                manualResumeTrusted(PausedResumeSource.USER, it, config)
            }?.let { hash("wifi:${it.networkId}:${it.ipv4Addresses.sorted()}:${it.ipv4Gateways.sorted()}") }
            val app = appSince?.takeIf { it > 0 && config.triggerApplications.isNotEmpty() }
                ?.let { hash("app:$it") }
            if (wifi == null && app == null) return null
            val scope = scopeFor(session, version, config, boot)
            return ManualResumeStamp(scope, wifi, app)
        }
    }
}

internal data class ManualResumeBinding(
    val stamp: ManualResumeStamp,
    val version: String,
) {
    fun rebindForVersion(
        running: SessionSnapshot,
        durableVersion: String?,
        config: SmartPauseConfig,
        boot: Int,
        overrideActive: Boolean,
    ): ManualResumeBinding? {
        if (!overrideActive) return null
        val next = durableVersion ?: return null
        val moved = stamp.rebindLive(running, version, next, config, boot) ?: return null
        return copy(stamp = moved, version = next)
    }
}

internal suspend fun SmartPausePolicy.commitResume(
    protect: Boolean,
    transition: suspend () -> Boolean,
): Boolean {
    val previous = manualOverride
    var committed = false
    markManualResume(protect)
    try {
        committed = transition()
        return committed
    } finally {
        if (!committed) markManualResume(previous)
    }
}
