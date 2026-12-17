package com.follow.clash.common

// The wire/storage schema is closed. No Phase4 payload, exception, URI, or
// caller-supplied string is ever put into the writer queue or serialized.
@androidx.annotation.Keep
internal enum class DiagnosticEvent {
    ipSuccess, ipPartial, ipFailed, ipCancelled, ipTimeout,
    ipSource1, ipSource2, ipSource3, ipSource4, ipSource5, ipSource6,
    ipSourceTimeout, ipSourceNetwork, ipSourceInvalid, ipSourceUnknown,
    coreNotReady, providerReady, providerFailed, providerTimeout,
    providerUnavailable, providerCancelled, selectionApplied, selectionFailed,
    selectionUnconfirmed, profileUpdated, profileFailed, profileCancelled,
    configApplied, configFailed, configFallback, configDegraded, backupCreated, backupFailed,
    restoreSuccess, restoreFailed, restorePartial, resourceSuccess, resourceFailed,
    probeFinished, probeFailed, probeCancelled,

    vpnStarted, vpnStartFailed, vpnStopped, vpnStopFailed, vpnRevoked,
    vpnPermissionDenied, vpnRecovered, vpnRecoveryFailed, vpnRecoveryRetry,
    smartPaused, smartResumed, smartTransitionFailed, handoverCleaned,
    handoverFailed, coreListenerFailed, exitCrash, exitAnr, exitLowMemory,
    exitRequested, exitUnknown, mainStarted, remoteStarted, vpnRevokePending, operationInterrupted, operationPending,
    mainMemory, remoteMemory, vpnRecoveryCancelledByStop, vpnUnexpectedRestart;

    val memory: Boolean get() = this == mainMemory || this == remoteMemory

    companion object {
        private val dart = entries.takeWhile { it != vpnStarted }.associateBy { it.name }
        fun fromDart(value: String): DiagnosticEvent? = if (value.length <= 32) dart[value] else null

        fun fromMark(name: String, fields: Map<String, Any?>): DiagnosticEvent? = when (name) {
            "vpn_state_transition" -> {
                val from = fields["old_state"]
                val to = fields["new_state"]
                val error = fields["error_code"]
                when {
                    fields["layer"] != "remote_session" || from == to || error == "VPN_REVOKED" -> null
                    from == "STARTING" && to == "RUNNING" -> vpnStarted
                    from == "STARTING" && to == "STOPPED" && error != null -> vpnStartFailed
                    from == "STOPPING" && to == "STOPPED" -> vpnStopped
                    else -> null
                }
            }
            "vpn_revoked" -> vpnRevoked
            "vpn_recovery_cancelled_by_stop" -> vpnRecoveryCancelledByStop
            "vpn_stop_cleanup_exhausted" -> vpnStopFailed
            "vpn_recovery_revocation_pending" -> vpnRevokePending
            "vpn_permission_result" -> vpnPermissionDenied.takeIf {
                fields["permission"] == "vpn" && fields["granted"] == false
            }
            "vpn_recovery_terminal_failed" -> vpnRecoveryFailed
            "vpn_process_recovery" -> when (fields["result"]) {
                "succeeded" -> vpnRecovered
                // This is reported before cleanup and the retry decision.
                "failed" -> vpnRecoveryRetry
                else -> null
            }
            "smart_pause_transition_complete" -> when {
                fields["result"] == false -> smartTransitionFailed
                fields["result"] != true -> null
                fields["session_state"] == "PAUSED" -> smartPaused
                fields["session_state"] == "RUNNING" -> smartResumed
                else -> null
            }
            "network_handover_close_connections_complete" -> when {
                fields["result"] == false || fields["resolver_reset"] == false -> handoverFailed
                fields["result"] == true && fields["resolver_reset"] == true -> handoverCleaned
                else -> null
            }
            "core_listener_action" -> coreListenerFailed.takeIf {
                fields["phase"] == "complete" && fields["result"] == false &&
                    (fields["method"] == "startListener" || fields["method"] == "stopListener")
            }
            else -> null
        }
    }
}

// Only remote-process evidence, consumed under the queue lock. No session
// identifiers, timestamps or user data are retained across marks.
internal class ExplicitStopObserver {
    private enum class Step { IDLE, REQUESTED, STOPPING, STOPPED, STARTING }
    private var step = Step.IDLE
    private var requestedFrom: String? = null

    fun reset() {
        step = Step.IDLE
        requestedFrom = null
    }

    fun unexpectedRestart(name: String, fields: Map<String, Any?>): Boolean {
        if (name == "vpn_service_dispatch") {
            reset() // Any new start, malformed dispatch or competing request cancels this chain.
            val state = fields["state"] as? String
            if (fields["action"] == "stop" && (state == "RUNNING" || state == "PAUSED" || state == "STARTING")) {
                requestedFrom = state
                step = Step.REQUESTED
            }
            return false
        }
        if (step == Step.IDLE) return false
        when (name) {
            "vpn_state_transition" -> {
                val from = fields["old_state"]
                val to = fields["new_state"]
                if (fields["layer"] != "remote_session" || !fields.containsKey("error_code") ||
                    fields["error_code"] != null
                ) {
                    reset()
                    return false
                }
                val running = to == "RUNNING" && (
                    step == Step.STOPPED && from == "STOPPED" ||
                        step == Step.STARTING && from == "STARTING"
                    )
                step = when {
                    step == Step.REQUESTED && from == requestedFrom && to == "STOPPING" -> Step.STOPPING
                    step == Step.STOPPING && from == "STOPPING" && to == "STOPPED" -> Step.STOPPED
                    step == Step.STOPPED && from == "STOPPED" && to == "STARTING" -> Step.STARTING
                    else -> Step.IDLE
                }
                requestedFrom = null
                return running
            }
            "vpn_recovery_checkpoint" -> {
                // The first erase races dispatch. The second runs after physical
                // shutdown and before STOPPED. A fresh start also erases the
                // checkpoint, but with a different reason (explicit_start_reset).
                val stopErase = fields["operation"] == "clear" && fields["reason"] == "explicit_stop" &&
                    when (fields["attempt"]) {
                        1 -> step == Step.REQUESTED || step == Step.STOPPING
                        2 -> step == Step.STOPPING
                        else -> false
                    }
                if (fields["result"] != true || (fields["operation"] != "save" && !stopErase)) reset()
            }
            "vpn_process_recovery" -> {
                // A failed attempt can retry without leaving STARTING. A terminal
                // failure has a separate mark and must end this observation.
                val attemptFailed = step == Step.STARTING && fields["result"] == "failed"
                if (fields["phase"] != "scheduled" && fields["result"] != "waiting" && !attemptFailed) reset()
            }
            "vpn_recovery_terminal_failed" -> reset()
            // Presence writes and normal delegate bind/unbind are side effects,
            // never authority to restart. Unexpected disconnects still reset.
            "vpn_session_presence", "vpn_remote_unbound", "vpn_remote_bind_begin", "vpn_remote_connected",
            "vpn_snapshot", "vpn_tun_observed", "vpn_recovery_anchor", "vpn_process_recovery_request" -> Unit
            else -> if (name.startsWith("vpn_")) reset()
        }
        return false
    }
}

internal val memoryBands = intArrayOf(64, 128, 192, 256, 384, 512, 768, 1024)

internal val durationBands = intArrayOf(50, 100, 250, 500, 1_000, 2_000, 5_000, 10_000, 30_000, 60_000, 300_000)

internal fun durationBand(ms: Long?): Int = when {
    ms == null || ms < 0 -> -1
    else -> durationBands.firstOrNull { ms <= it } ?: Int.MAX_VALUE
}
