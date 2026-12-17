package com.follow.clash.common

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class VpnDiagnosticSignalsTest {
    @Test
    fun ignoreUnverifiedCallbacksUntilOwnerChecksAndFinalReadback() {
        val failed = mapOf("action" to "start", "success" to false, "error_code" to "SERVICE_DISCONNECTED")
        assertNull(DiagnosticEvent.fromMark("vpn_remote_disconnected", mapOf("state" to "RUNNING")))
        assertNull(DiagnosticEvent.fromMark("vpn_service_result", failed))
        val events = mutableListOf<DiagnosticEvent>()
        val queue = DiagnosticQueue({}) { batch -> events.addAll(batch.items.map { it.event }) }
        queue.switchTo(1L)
        // An initially lost callback followed by confirmed RUNNING is not a failure.
        queue.mark(false, "vpn_service_result", failed)
        queue.mark(true, "vpn_state_transition", mapOf(
            "layer" to "remote_session", "old_state" to "STARTING", "new_state" to "RUNNING",
        ))
        queue.mark(false, "command_readback_unknown", emptyMap())
        queue.mark(true, "start_configuration_rejected", emptyMap())
        queue.mark(true, "session_not_operational", emptyMap())
        queue.mark(true, "session_service_lost", emptyMap())
        queue.flush()
        assertEquals(listOf(DiagnosticEvent.vpnStarted, DiagnosticEvent.vpnCommandUnknown,
            DiagnosticEvent.vpnStartRejected, DiagnosticEvent.vpnStateMismatch, DiagnosticEvent.vpnServiceLost), events)
    }

    @Test
    fun aRecoveryDoesNotAlsoReportAnExplicitStartOutcome() {
        fun fromRecovery(state: String, code: String?) = DiagnosticEvent.fromMark(
            "vpn_state_transition", mapOf(
                "layer" to "remote_session", "old_state" to "STARTING", "new_state" to state,
                "error_code" to code, "recovery_owner" to true,
            ),
        )
        assertNull(fromRecovery("STOPPED", "SERVICE_DISCONNECTED"))
        assertNull(fromRecovery("RUNNING", null))
        assertEquals(DiagnosticEvent.vpnRecoveryFailed,
            DiagnosticEvent.fromMark("vpn_recovery_terminal_failed", emptyMap()))
        assertEquals(DiagnosticEvent.vpnRecovered,
            DiagnosticEvent.fromMark("vpn_process_recovery", mapOf("result" to "succeeded")))
    }

    @Test
    fun restorationRequiresAllBrokenGuardsAndOnlyOnceInTheCurrentGeneration() {
        val events = mutableListOf<DiagnosticEvent>()
        val queue = DiagnosticQueue({}) { batch -> events.addAll(batch.items.map { it.event }) }
        queue.switchTo(1L)
        fun alarm(success: Boolean) = queue.mark(true, "recovery_alarm", mapOf("result" to success))
        fun checkpoint(success: Boolean) = queue.mark(true, "vpn_recovery_checkpoint",
            mapOf("operation" to "save", "result" to success))
        fun anchor(success: Boolean) = queue.mark(true, "vpn_recovery_anchor",
            mapOf("operation" to "arm", "result" to success))
        queue.mark(true, "vpn_process_recovery_request", mapOf("dispatched" to false))
        alarm(true)
        checkpoint(false)
        repeat(50) { alarm(false) }
        anchor(false)
        checkpoint(true)
        alarm(true)
        queue.flush()
        assertEquals(listOf(DiagnosticEvent.recoveryProtectionLost), events)
        anchor(true)
        alarm(true)
        queue.flush()
        assertEquals(listOf(DiagnosticEvent.recoveryProtectionLost, DiagnosticEvent.recoveryProtectionRestored), events)
        events.clear()
        anchor(false)
        queue.switchTo(2L)
        anchor(true)
        queue.flush()
        assertEquals(emptyList(), events)
        queue.mark(true, "vpn_process_recovery_request", mapOf("eligible" to true, "dispatched" to false))
        queue.flush()
        assertEquals(listOf(DiagnosticEvent.recoveryProtectionLost), events)
    }

    @Test
    fun effectivePathChangeIsIndependentOfCleanupAndRetriesAreCoalesced() {
        val events = mutableListOf<DiagnosticEvent>()
        val queue = DiagnosticQueue({}) { batch -> events.addAll(batch.items.map { it.event }) }
        queue.switchTo(1L)
        fun network(changed: Boolean, replaced: Boolean) = queue.mark(true, "network_update_applied",
            mapOf("path_changed" to changed, "replaced_path" to replaced))
        network(true, false)
        network(false, true)
        network(true, true)
        queue.mark(true, "smart_pause_override_save", mapOf("result" to false))
        repeat(5) { queue.mark(true, "smart_retry_exhausted", emptyMap()) }
        queue.mark(true, "smart_pause_retry", mapOf("kind" to "transition"))
        queue.mark(true, "smart_retry_exhausted", emptyMap())
        repeat(3) { queue.mark(true, "smart_unknown_exhausted", emptyMap()) }
        queue.mark(true, "smart_pause_retry", mapOf("kind" to "transition"))
        queue.mark(true, "smart_unknown_exhausted", emptyMap())
        queue.mark(true, "smart_pause_retry", mapOf("kind" to "unknown"))
        queue.mark(true, "smart_unknown_exhausted", emptyMap())
        queue.flush()
        assertEquals(listOf(DiagnosticEvent.networkChanged, DiagnosticEvent.manualResumeSaveFailed,
            DiagnosticEvent.smartRetryExhausted, DiagnosticEvent.smartRetryExhausted,
            DiagnosticEvent.smartRetryExhausted, DiagnosticEvent.smartRetryExhausted), events)
    }

    @Test
    fun stoppedTransitionsAlwaysResetProtectionEvenWhenTheyAlsoHaveAnOutcome() {
        for (prior in listOf("STOPPING", "STARTING")) {
            val events = mutableListOf<DiagnosticEvent>()
            val queue = DiagnosticQueue({}) { batch -> events.addAll(batch.items.map { it.event }) }
            queue.switchTo(1L)
            queue.mark(true, "recovery_alarm", mapOf("result" to false))
            queue.mark(true, "vpn_state_transition", mapOf("layer" to "remote_session",
                "old_state" to prior, "new_state" to "STOPPED", "error_code" to "INTERNAL_ERROR"))
            queue.mark(true, "vpn_state_transition", mapOf("layer" to "remote_session",
                "old_state" to "STOPPED", "new_state" to "STARTING"))
            queue.mark(true, "recovery_alarm", mapOf("result" to true))
            queue.mark(true, "recovery_alarm", mapOf("result" to false))
            queue.flush()
            val outcome = if (prior == "STOPPING") DiagnosticEvent.vpnStopped else DiagnosticEvent.vpnStartFailed
            assertEquals(listOf(DiagnosticEvent.recoveryProtectionLost, outcome, DiagnosticEvent.recoveryProtectionLost),
                events)
        }
    }
}
