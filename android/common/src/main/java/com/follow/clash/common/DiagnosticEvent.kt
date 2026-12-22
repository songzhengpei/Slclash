package com.follow.clash.common

// The wire/storage schema is closed. No Phase4 payload, exception, URI, or
// caller-supplied string is ever put into the writer queue or serialized.
@androidx.annotation.Keep
internal enum class DiagnosticEvent {
    ipSuccess, ipPartial, ipFailed, ipCancelled, ipTimeout, ipSource1, ipSource2, ipSource3,
    ipSource4, ipSource5, ipSource6, ipSourceTimeout, ipSourceNetwork, ipSourceInvalid,
    ipSourceUnknown, coreNotReady, providerReady, providerFailed, providerTimeout,
    providerUnavailable, providerCancelled, selectionApplied, selectionFailed,
    selectionUnconfirmed, profileUpdated, profileFailed, profileCancelled, configApplied,
    configFailed, configFallback, configDegraded, backupCreated, backupFailed, restoreSuccess,
    restoreFailed, restorePartial, resourceSuccess, resourceFailed, probeFinished, probeFailed,
    probeCancelled, providerRefreshed, providerRefreshFailed, providerImported,
    providerImportFailed, providerRefreshUnknown, providerImportUnknown, selectionMirrorFailed,
    providerStreak, providerRecovered, profileAutomatic, profileManual, profileUrlImport,
    profileFileImport, profileEdit, profileDownloadFailed, profileValidationFailed,
    profileWriteFailed, profileApplied, profileApplyFailed, profileStreak, profileRecovered,
    settingsApplied, settingsRejected, settingsRolledBack, settingsRollbackFailed,
    settingsDeferred, preferenceRestoreFailed, backupSaved, backupSaveFailed, backupSaveCancelled,
    backupSaveUnknown, backupUploaded, backupUploadFailed, restoreRead, restoreReadFailed,
    restoreDownloaded, restoreDownloadFailed, resourceUnconfirmed, probeHealth, probeGpt,
    probeYoutube, probeAutomatic, probeManual, probePreparationFailed, probeNoSamples,
    probeNonePassed, probeCacheReadFailed, probeCacheWriteFailed, probeHealthAttempted,
    probeHealthValid, probeHealthPassed, probeGptAttempted, probeGptValid, probeGptPassed,
    probeYoutubeAttempted, probeYoutubeValid, probeYoutubePassed, coreTransportUnknown,
    coreRejected, coreParseFailed, coreConnectFailed, coreInitFailed, appFrameworkError, appReady,
    appInitFailed, appPreferenceCorrupt,
    configMaterialization, configOwnership, configInput,
    configParse, configDependencies, configListeners,
    configCommit, configStart, configProjection,
    ipSourceHttp, ipSourceTls, ipSourceRateLimit,
    providerRuleFailed, providerProxyFailed, coreMissingProvider,
    coreMissingStats, coreMissingOther, ipWinner1,
    ipWinner2, ipWinner3, ipWinner4,
    ipWinner5, ipWinner6,
    vpnStarted, vpnStartFailed, vpnStopped, vpnStopFailed,
    vpnRevoked, vpnPermissionDenied, vpnRecovered, vpnRecoveryFailed, vpnRecoveryRetry,
    smartPaused, smartResumed, smartTransitionFailed, handoverCleaned, handoverFailed,
    coreListenerFailed, exitCrash, exitAnr, exitLowMemory, exitRequested, exitUnknown,
    mainStarted, remoteStarted, vpnRevokePending, operationInterrupted, operationPending,
    mainMemory, remoteMemory, vpnRecoveryCancelledByStop, vpnUnexpectedRestart, vpnServiceLost,
    vpnStateMismatch, vpnStartRejected, vpnCommandUnknown, recoveryProtectionLost,
    recoveryProtectionRestored, networkChanged, smartRetryExhausted, manualResumeSaveFailed,
    providerAutoSuccess, providerAutoFailed, remoteExitCrash, remoteExitAnr, remoteExitLowMemory,
    remoteExitRequested, remoteExitUnknown, remoteConfirmed, remoteCoverageGap, diagnosticWrite,
    diagnosticQueue, diagnosticWriteFailed,
    smartUserResume, smartPolicyResume, smartManualPause,
    smartWifiPause, smartAppPause, smartBothPause,
    smartOverrideSet, smartOverrideMoved, smartOverrideExpired,
    smartRulesChanged, smartOverrideLost, listenerPortBusy;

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
                    from == "STARTING" && fields["recovery_owner"] == true -> null
                    from == "STARTING" && to == "RUNNING" -> vpnStarted
                    from == "STARTING" && to == "STOPPED" && error != null -> vpnStartFailed
                    from == "STOPPING" && to == "STOPPED" -> vpnStopped
                    else -> null
                }
            }
            // Service admission and final readback are authoritative. Never
            // infer these outcomes from a stale disconnect or early callback.
            "session_service_lost" -> vpnServiceLost
            "session_not_operational" -> vpnStateMismatch
            "start_configuration_rejected" -> vpnStartRejected
            "command_readback_unknown" -> vpnCommandUnknown
            "smart_transition_cause" -> when (fields["source"]) {
                "user" -> smartUserResume
                "policy" -> smartPolicyResume
                "manual" -> smartManualPause
                "native_policy" -> when (fields["trigger"]) {
                    "app" -> smartAppPause
                    "wifi" -> smartWifiPause
                    "both" -> smartBothPause
                    else -> null
                }
                else -> null
            }
            "smart_pause_override_changed" -> when {
                fields["source"] == "user" && fields["manual_override"] == true -> smartOverrideSet
                fields["source"] == "policy" && fields["manual_override"] == false -> smartOverrideExpired
                else -> null
            }
            "smart_override_transfer" -> when (fields["result"]) {
                true -> smartOverrideMoved
                false -> smartOverrideLost
                else -> null
            }
            "smart_override_rules_changed" -> smartRulesChanged
            "smart_pause_override_save" -> manualResumeSaveFailed.takeIf { fields["result"] == false }
            "network_update_applied" -> networkChanged.takeIf {
                fields["path_changed"] == true && fields["replaced_path"] == true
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
            "core_listener_action" -> if (fields["phase"] == "callback" &&
                fields["method"] == "startListener" && fields["port_in_use"] == true &&
                fields["result"] == false) listenerPortBusy else coreListenerFailed.takeIf {
                fields["phase"] == "complete" && fields["result"] == false &&
                    (fields["method"] == "startListener" || fields["method"] == "stopListener")
            }
            else -> null
        }
    }
}

// Coalesce repeated failures of each protection. Do not declare recovery
// until the last observed failed component has reported success. Lifetime
// is one process, consent generation and active session, never disk-backed.
internal class ProtectionObserver {
    private enum class Guard { CHECKPOINT, ANCHOR, ALARM, DISPATCH }
    private val failed = mutableSetOf<Guard>()
    private var exhausted = false
    private var unknownExhausted = false

    fun reset() {
        failed.clear()
        exhausted = false
        unknownExhausted = false
    }

    fun observe(name: String, fields: Map<String, Any?>): DiagnosticEvent? {
        val guard = when (name) {
            "vpn_state_transition" -> {
                if (fields["layer"] == "remote_session" && fields["new_state"] == "STOPPED") reset()
                return null
            }
            "smart_pause_retry" -> {
                if (fields["kind"] == "unknown") unknownExhausted = false else exhausted = false
                return null
            }
            "smart_unknown_exhausted" -> {
                if (unknownExhausted) return null
                unknownExhausted = true
                return DiagnosticEvent.smartRetryExhausted
            }
            "smart_retry_exhausted" -> {
                if (exhausted) return null
                exhausted = true
                return DiagnosticEvent.smartRetryExhausted
            }
            "vpn_recovery_checkpoint" -> if (fields["operation"] == "save") Guard.CHECKPOINT else return null
            "vpn_recovery_anchor" -> if (fields["operation"] == "arm") Guard.ANCHOR else return null
            "recovery_alarm" -> Guard.ALARM
            "vpn_process_recovery_request" -> if (fields["eligible"] == true) Guard.DISPATCH else return null
            else -> return null
        }
        val ok = (if (guard == Guard.DISPATCH) fields["dispatched"] else fields["result"]) as? Boolean
            ?: return null
        return if (!ok) {
            val first = failed.isEmpty()
            failed.add(guard)
            if (first) DiagnosticEvent.recoveryProtectionLost else null
        } else if (failed.remove(guard) && failed.isEmpty()) {
            DiagnosticEvent.recoveryProtectionRestored
        } else null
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
