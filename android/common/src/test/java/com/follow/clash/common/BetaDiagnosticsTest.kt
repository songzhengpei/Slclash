package com.follow.clash.common

import java.io.File
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.util.concurrent.Executors
import java.util.zip.CRC32
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFails
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

class BetaDiagnosticsTest {
    private val root = Files.createTempDirectory("beta-counters").toFile()
    private val folder = File(root, "private")
    private var clock = 1000 * HOUR + 54321
    private val installed = clock - HOUR
    private var failRename = false
    private val ip = DiagnosticEvent.ipPartial

    private fun store(build: Int = 42, update: Long = installed) = DiagnosticStore(
        folder, "9.9.9", build, update,
        replace = { staged, live ->
            if (failRename) throw IOException("simulated failure")
            Files.move(staged.toPath(), live.toPath(), StandardCopyOption.REPLACE_EXISTING)
        },
        now = { clock },
    )

    @AfterTest
    fun cleanup() {
        root.deleteRecursively()
    }

    @Suppress("UNCHECKED_CAST")
    private val StoreState.rows get() = report["rows"] as List<Map<String, Any>>

    @Test
    fun defaultOffDoesNotCreateStorageOrReadExitHistory() {
        val disk = store()
        var queries = 0
        val state = disk.query { queries++; emptyList() }
        assertEquals(0L, disk.generation())
        assertEquals(false, state.report["enabled"])
        assertEquals(0L, state.report["sinceMs"])
        assertTrue(state.rows.isEmpty())
        assertEquals(0, queries)
        assertFalse(folder.exists())
    }

    @Test
    fun dartCannotInjectArbitraryDataOrForgeNativeEvents() {
        assertEquals(ip, DiagnosticEvent.fromDart("ipPartial"))
        assertNull(DiagnosticEvent.fromDart("vpnStarted"))
        assertNull(DiagnosticEvent.fromDart("ipFailed?secret"))
        assertNull(DiagnosticEvent.fromDart("s".repeat(300)))
        val fields = mapOf("phase" to "complete", "message" to "secret", "method" to "startListener", "result" to false)
        assertNull(DiagnosticEvent.fromMark("unknown", fields))
        assertNull(DiagnosticEvent.fromMark("core_listener_action", fields + ("phase" to "callback")))
        assertEquals(DiagnosticEvent.coreListenerFailed, DiagnosticEvent.fromMark("core_listener_action", fields))
        assertNull(DiagnosticEvent.fromMark("vpn_permission_result", mapOf("permission" to "notification", "granted" to false)))
    }

    @Test
    fun nativeCountsUseConfirmedTransitionsAndNeverCountRepeatedSnapshots() {
        fun state(from: String, to: String, code: String? = null) = DiagnosticEvent.fromMark(
            "vpn_state_transition",
            mapOf("layer" to "remote_session", "old_state" to from, "new_state" to to, "error_code" to code),
        )
        assertNull(state("RUNNING", "RUNNING"))
        assertNull(state("RUNNING", "PAUSED"))
        assertNull(state("STARTING", "STOPPED"))
        assertEquals(DiagnosticEvent.vpnStarted, state("STARTING", "RUNNING"))
        assertEquals(DiagnosticEvent.vpnStartFailed, state("STARTING", "STOPPED", "CORE_INIT_FAILED"))
        assertEquals(DiagnosticEvent.vpnStopped, state("STOPPING", "STOPPED"))
        assertNull(state("STOPPING", "STOPPED", "VPN_REVOKED"))
        assertEquals(DiagnosticEvent.vpnStopped, state("STOPPING", "STOPPED", "RECOVERY_REVOCATION_PENDING"))
        assertEquals(DiagnosticEvent.vpnRevokePending, DiagnosticEvent.fromMark("vpn_recovery_revocation_pending", emptyMap()))
        assertEquals(DiagnosticEvent.vpnStopFailed, DiagnosticEvent.fromMark("vpn_stop_cleanup_exhausted", emptyMap()))
        fun recovered(result: String, attempt: Int) = DiagnosticEvent.fromMark(
            "vpn_process_recovery", mapOf("result" to result, "attempt" to attempt),
        )
        assertNull(recovered("waiting", 1))
        assertNull(recovered("invalidated", 1))
        assertEquals(DiagnosticEvent.vpnRecoveryRetry, recovered("failed", 1))
        assertEquals(DiagnosticEvent.vpnRecoveryRetry, recovered("failed", 3))
        assertEquals(DiagnosticEvent.vpnRecoveryFailed,
            DiagnosticEvent.fromMark("vpn_recovery_terminal_failed", emptyMap()))
        assertEquals(DiagnosticEvent.vpnRecovered, recovered("succeeded", 2))
        assertEquals(DiagnosticEvent.vpnRecoveryCancelledByStop,
            DiagnosticEvent.fromMark("vpn_recovery_cancelled_by_stop", emptyMap()))
        assertEquals(DiagnosticEvent.smartResumed, DiagnosticEvent.fromMark(
            "smart_pause_transition_complete", mapOf("result" to true, "session_state" to "RUNNING"),
        ))
        assertEquals(DiagnosticEvent.handoverFailed, DiagnosticEvent.fromMark(
            "network_handover_close_connections_complete", mapOf("result" to true, "resolver_reset" to false),
        ))
    }

    private class StopTrace(val remote: Boolean = true) {
        private val events = mutableListOf<DiagnosticEvent>()
        val queue = DiagnosticQueue({}) { batch -> events.addAll(batch.items.map { it.event }) }
            .apply { switchTo(1L) }

        fun mark(name: String, fields: Map<String, Any?> = emptyMap()) {
            queue.mark(remote, name, fields)
        }

        fun dispatch(action: String, state: String = "RUNNING") =
            mark("vpn_service_dispatch", mapOf("action" to action, "state" to state))

        fun transition(from: String, to: String, code: String? = null, layer: String = "remote_session") =
            mark("vpn_state_transition", mapOf(
                "layer" to layer, "old_state" to from, "new_state" to to, "error_code" to code,
            ))

        fun erase(attempt: Int, result: Boolean = true, reason: String = "explicit_stop") =
            mark("vpn_recovery_checkpoint", mapOf(
                "operation" to "clear", "reason" to reason, "attempt" to attempt, "result" to result,
            ))

        fun stop(code: String? = null) {
            dispatch("stop")
            erase(1)
            transition("RUNNING", "STOPPING")
            mark("vpn_session_presence", mapOf("operation" to "write", "state" to "STOPPING"))
            erase(2)
            mark("vpn_remote_unbound")
            transition("STOPPING", "STOPPED", code)
            mark("vpn_session_presence", mapOf("operation" to "delete", "state" to "STOPPED"))
        }

        fun result(): List<DiagnosticEvent> {
            queue.flush()
            return events
        }
    }

    @Test
    fun confirmedStopThenUnrequestedRemoteRunningCountsOnceAlongsideNormalMarks() {
        with(StopTrace()) {
            stop()
            mark("vpn_process_recovery", mapOf("phase" to "scheduled"))
            transition("STOPPED", "STARTING")
            mark("vpn_session_presence", mapOf("operation" to "write", "state" to "STARTING"))
            mark("vpn_remote_bind_begin")
            mark("vpn_remote_connected")
            mark("vpn_recovery_checkpoint", mapOf("operation" to "save", "result" to true))
            transition("STARTING", "RUNNING")
            transition("RUNNING", "RUNNING")
            val events = result()
            assertEquals(1, events.count { it == DiagnosticEvent.vpnUnexpectedRestart })
            assertEquals(1, events.count { it == DiagnosticEvent.vpnStarted })
            assertEquals(1, events.count { it == DiagnosticEvent.vpnStopped })
        }
        with(StopTrace()) {
            dispatch("stop", "PAUSED")
            transition("PAUSED", "STOPPING")
            erase(1)
            erase(2)
            transition("STOPPING", "STOPPED")
            transition("STOPPED", "RUNNING")
            assertEquals(1, result().count { it == DiagnosticEvent.vpnUnexpectedRestart })
        }
        assertNull(DiagnosticEvent.fromDart("vpnUnexpectedRestart"))
    }

    @Test
    fun recoveryAttemptMayRetryInStartingButTerminalFailureEndsObservation() {
        for (terminal in listOf(false, true)) {
            with(StopTrace()) {
                stop()
                mark("vpn_process_recovery", mapOf("phase" to "scheduled"))
                transition("STOPPED", "STARTING")
                mark("vpn_process_recovery", mapOf("result" to "failed", "attempt" to 1))
                if (terminal) mark("vpn_recovery_terminal_failed")
                mark("vpn_remote_unbound")
                mark("vpn_remote_bind_begin")
                mark("vpn_remote_connected")
                transition("STARTING", "RUNNING")
                val events = result()
                assertEquals(1, events.count { it == DiagnosticEvent.vpnRecoveryRetry })
                assertEquals(terminal, DiagnosticEvent.vpnRecoveryFailed in events)
                assertEquals(!terminal, DiagnosticEvent.vpnUnexpectedRestart in events)
            }
        }
    }

    @Test
    fun noRestartInferenceAcrossRequestsErrorsAmbiguousEvidenceOrConsentChanges() {
        fun ignored(remote: Boolean = true, prepare: StopTrace.() -> Unit) {
            with(StopTrace(remote)) {
                prepare()
                transition("STOPPED", "STARTING")
                transition("STARTING", "RUNNING")
                assertFalse(DiagnosticEvent.vpnUnexpectedRestart in result())
            }
        }
        ignored(remote = false) { stop() }
        ignored { transition("RUNNING", "STOPPING"); transition("STOPPING", "STOPPED") }
        ignored { dispatch("stop"); transition("RUNNING", "STOPPING") }
        ignored { dispatch("stop"); transition("STOPPING", "STOPPED") }
        ignored { stop("RECOVERY_REVOCATION_PENDING") }
        ignored { stop(); dispatch("start", "STOPPED") }
        ignored { stop(); dispatch("unknown") }
        ignored { dispatch("stop"); transition("RUNNING", "STOPPING"); dispatch("start"); transition("STOPPING", "STOPPED") }
        ignored { stop(); erase(1, reason = "explicit_start_reset") }
        ignored { stop(); erase(2) } // a later stop cannot inherit the old observation
        ignored {
            dispatch("stop")
            transition("RUNNING", "STOPPING")
            erase(2, result = false)
            transition("STOPPING", "STOPPED")
        }
        ignored {
            dispatch("stop")
            transition("RUNNING", "STOPPING")
            erase(2, reason = "explicit_start_reset")
            transition("STOPPING", "STOPPED")
        }
        ignored { stop(); mark("vpn_remote_disconnected") }
        ignored { stop(); mark("vpn_revoked") }
        ignored { stop(); transition("STOPPED", "STARTING", layer = "other") }
        ignored { stop(); queue.switchTo(2L) }
        ignored { stop(); queue.switchTo(0L); queue.switchTo(2L) }
        ignored { queue.switchTo(0L); stop(); queue.switchTo(2L) }
        with(StopTrace()) {
            stop()
            transition("STOPPED", "STARTING")
            dispatch("start", "STARTING")
            transition("STARTING", "RUNNING")
            assertFalse(DiagnosticEvent.vpnUnexpectedRestart in result())
        }
    }

    @Test
    fun coarseTimesCountsAndLatencySurviveReopenWithoutRawPayload() {
        val disk = store()
        val gen = disk.query(enable = true).generation
        clock += 61_000
        val older = Observation(ip, clock - 61_000, durationBand(100))
        val newer = Observation(ip, clock, durationBand(1153))
        disk.append(Batch(gen, listOf(newer, older, Observation(DiagnosticEvent.ipSourceUnknown, clock)), 3))
        val saved = store().query()
        val row = saved.rows.single { it["event"] == "ipPartial" }
        assertEquals(2, row["count"])
        assertEquals(2000, row["maxMs"])
        assertEquals(1000 * HOUR, row["hourMs"])
        assertEquals(1000 * HOUR, row["firstMs"])
        assertEquals(1000 * HOUR + 60_000, row["lastMs"])
        assertEquals(3, saved.report["lost"])
        assertEquals(-1, durationBand(null))
        assertEquals(Int.MAX_VALUE, durationBand(Long.MAX_VALUE))
    }

    @Test
    fun clearAndDisableFenceStaleBatchesAcrossProcessesEvenWithFrozenClock() {
        val main = store()
        val remote = store()
        val first = main.query(enable = true).generation
        val reset = main.query(clear = true)
        assertTrue(reset.report["enabled"] == true)
        assertNotEquals(first, reset.generation)
        remote.append(Batch(first, listOf(Observation(ip, clock)), 5))
        assertTrue(main.query().rows.isEmpty())
        assertEquals(0, main.query().report["lost"])
        remote.append(Batch(reset.generation, listOf(Observation(ip, clock)), 0))
        assertEquals(1, main.query().rows.size)
        main.query(enable = false)
        assertFalse(File(folder, "summary").exists())
        assertEquals(0L, remote.generation())
        main.query(enable = true)
        remote.append(Batch(reset.generation, listOf(Observation(ip, clock)), 1))
        assertTrue(main.query().rows.isEmpty())
    }

    @Test
    fun exitHistoryIsFilteredAtConsentAndNeverReplayedAfterClear() {
        val disk = store()
        disk.query(enable = true)
        val first = clock
        clock += 10
        val exits = listOf(first - 1, first, first + 3, clock + 1).map { Observation(DiagnosticEvent.exitAnr, it) }
        repeat(2) { assertEquals(1, disk.query { exits }.rows.single()["count"]) }
        assertTrue(disk.query(clear = true) { exits }.rows.isEmpty())
        assertTrue(disk.query { exits }.rows.isEmpty())
        val unavailable = disk.query { throw SecurityException() }
        assertEquals(false, unavailable.report["exitHistoryAvailable"])
        assertEquals(true, unavailable.report["enabled"])
    }

    @Test
    fun incompatibleLedgerCannotCarryConsentAcrossVersions() {
        val generation = store().query(enable = true).generation
        assertNotEquals(0L, generation)
        val oldBatch = Batch(generation, listOf(Observation(ip, clock)), 0)
        store().append(oldBatch)
        assertEquals(generation, store().generation())
        assertEquals(1, store().query().rows.single()["count"])

        // Change only the format marker. Keep the checksum valid to isolate version handling.
        val summary = File(folder, "summary")
        val bytes = summary.readBytes()
        val buffer = ByteBuffer.wrap(bytes)
        assertEquals(0x53434405, buffer.getInt(0))
        buffer.putInt(0, 0x53434404)
        val checksumOffset = bytes.size - Long.SIZE_BYTES
        val checksum = CRC32().apply { update(bytes, 0, checksumOffset) }
        buffer.putLong(checksumOffset, checksum.value)
        summary.writeBytes(bytes)

        assertEquals(0L, store().generation())
        assertFalse(summary.exists())
        assertEquals(false, store().query().report["enabled"])
        val fresh = store().query(enable = true)
        assertNotEquals(0L, fresh.generation)
        assertNotEquals(generation, fresh.generation)
        store().append(oldBatch)
        assertTrue(store().query().rows.isEmpty())
    }

    @Test
    fun anotherBuildOrInstallCannotReuseConsent() {
        val old = store()
        old.query(enable = true)
        assertEquals(0L, store(build = 43).generation())
        old.query(enable = true)
        assertEquals(0L, store(update = installed + 1).generation())
        old.query(enable = true)
        old.purge()
        assertEquals(0L, old.generation())
    }

    @Test
    fun manualResumeAndPortDetailsAreClosedAndSeparateFromTotals() {
        fun cause(source: String, trigger: String? = null) = DiagnosticEvent.fromMark(
            "smart_transition_cause", mapOf("source" to source, "trigger" to trigger),
        )
        assertEquals(DiagnosticEvent.smartUserResume, cause("user"))
        assertEquals(DiagnosticEvent.smartPolicyResume, cause("policy"))
        assertEquals(DiagnosticEvent.smartAppPause, cause("native_policy", "app"))
        assertEquals(DiagnosticEvent.smartWifiPause, cause("native_policy", "wifi"))
        assertEquals(DiagnosticEvent.smartBothPause, cause("native_policy", "both"))
        assertNull(cause("native_policy", "unknown"))
        assertNull(DiagnosticEvent.fromDart("smartOverrideMoved"))
        assertEquals(DiagnosticEvent.smartOverrideMoved,
            DiagnosticEvent.fromMark("smart_override_transfer", mapOf("result" to true)))
        assertEquals(DiagnosticEvent.listenerPortBusy, DiagnosticEvent.fromMark(
            "core_listener_action", mapOf("phase" to "callback", "method" to "startListener",
                "port_in_use" to true, "result" to false),
        ))
    }

    @Test
    fun compactBandsRoundTripAllBucketsAndOverflow() {
        val disk = store()
        val generation = disk.query(enable = true).generation
        val times = listOf(-1) + durationBands.toList() + Int.MAX_VALUE
        val peaks = memoryBands.toList() + Int.MAX_VALUE
        val items = times.mapIndexed { i, value -> Observation(ip, clock + i * HOUR, value) } +
            peaks.mapIndexed { i, value -> Observation(DiagnosticEvent.mainMemory, clock + i * HOUR, value) }
        clock += times.size * HOUR
        disk.append(Batch(generation, items, 0))
        val rows = store().query().rows.sortedBy { it["hourMs"] as Long }
        assertEquals(times, rows.filter { it["event"] == "ipPartial" }.map { it["maxMs"] as Int })
        assertEquals(peaks, rows.filter { it["event"] == "mainMemory" }.map { it["peakMb"] as Int })
    }

    @Test
    fun allEventTypesFitSevenDaysWithBothFilesAndThenExpire() {
        val disk = store()
        val gen = disk.query(enable = true).generation
        val items = (0..167).flatMap { hour ->
            DiagnosticEvent.entries.map { Observation(it, clock + hour * HOUR, if (it.memory) 128 else -1) }
        }
        clock += 167 * HOUR
        disk.append(Batch(gen, items, 1))
        assertTrue(DiagnosticEvent.entries.size * 169 <= MAX_ROWS)
        assertEquals(items.size, disk.query().rows.size)
        assertTrue(File(folder, "summary").length() * 2 < 1_000_000)
        clock += 168 * HOUR
        val state = disk.query()
        assertTrue(state.rows.isEmpty())
        assertEquals(0, state.report["lost"])
    }

    @Test
    fun concurrentStoreWritersPreserveBothContributions() {
        val generation = store().query(enable = true).generation
        val pool = Executors.newFixedThreadPool(2)
        try {
            val work = List(2) {
                pool.submit {
                    val disk = store()
                    repeat(4) { disk.append(Batch(generation, listOf(Observation(ip, clock)), 0)) }
                }
            }
            work.forEach { it.get() }
        } finally {
            pool.shutdownNow()
        }
        assertEquals(8, store().query().rows.single()["count"])
    }

    @Test
    fun burstLossIsBoundedAndDelayedFlushCannotUndoClear() {
        val disk = store()
        val callbacks = mutableListOf<Runnable>()
        val queue = DiagnosticQueue({ callbacks.add(it) }, disk::append)
        queue.offer(ip, at = clock)
        assertTrue(callbacks.isEmpty())
        queue.switchTo(disk.query(enable = true).generation)
        repeat(5000) { queue.offer(ip, at = clock) }
        callbacks.single().run()
        val saved = disk.query()
        assertEquals(256, saved.rows.single()["count"])
        assertEquals(4744, saved.report["lost"])
        queue.offer(ip, at = clock)
        disk.query(clear = true)
        callbacks.last().run()
        assertTrue(disk.query().rows.isEmpty())
    }

    @Test
    fun corruptColdStartStillAllowsDisableAndFreshOptIn() {
        val disk = store()
        disk.query(enable = true)
        File(folder, "summary").writeText("corrupt")
        val session = DiagnosticRuntime(store(), {}, remote = false)
        session.refresh()
        session.queue.offer(ip, at = clock)
        assertFails { session.query(null, false) { null } }
        assertEquals(false, session.query(false, false) { null }["enabled"])
        assertFalse(File(folder, "summary").exists())
        assertEquals(true, session.query(true, false) { null }["enabled"])
        assertTrue(disk.query().rows.isEmpty())
        session.queue.offer(ip, at = clock)
        session.queue.flush()
        assertEquals(1, disk.query().rows.single { it["event"] == ip.name }["count"])
    }

    @Test
    fun remoteConsentCanResyncAfterMissedBroadcastWithoutAnIdleTimer() {
        val disk = store()
        val session = DiagnosticRuntime(store(), {}, remote = true)
        session.refresh()
        assertTrue(session.shouldRefresh(1L))
        disk.query(enable = true)
        assertFalse(session.shouldRefresh(29_999L))
        assertTrue(session.shouldRefresh(30_001L))
        session.refresh()
        session.queue.offer(ip, at = clock)
        session.queue.flush()
        assertEquals(1, disk.query().rows.single { it["event"] == ip.name }["count"])
        disk.query(enable = false)
        session.queue.offer(ip, at = clock)
        session.queue.flush()
        assertFalse(File(folder, "summary").exists())
        session.refresh()
        session.queue.offer(ip, at = clock)
        assertFalse(DiagnosticRuntime(disk, {}, remote = false).shouldRefresh(50_000L))
    }

    @Test
    fun pendingIsAnEphemeralGaugeAndEndClearsEvenALongTicket() {
        val disk = store()
        val generation = disk.query(enable = true).generation
        val ticket = Ticket(Operation.ip, Long.MAX_VALUE - 123)
        val begin = Boundary(ticket, true, clock)
        disk.append(Batch(generation, emptyList(), 0, listOf(begin, begin)))
        clock += 60_000L
        assertTrue(disk.query().rows.isEmpty())
        clock++
        repeat(2) {
            val row = disk.query().rows.single()
            assertEquals("operationPending", row["event"])
            assertEquals(1, row["count"])
            assertFalse(row.toString().contains(ticket.number.toString()))
            assertEquals(mapOf("ip" to mapOf("count" to 1, "maxMs" to 300_000)), row["tasks"])
        }
        disk.append(Batch(generation, listOf(Observation(ip, clock)), 0, listOf(begin.copy(begin = false))))
        assertEquals("ipPartial", disk.query().rows.single()["event"])
        store().generation(newMainProcess = true)
        assertEquals("ipPartial", disk.query().rows.single()["event"])
    }

    @Test
    fun onlyFreshMainConsumesUnfinishedTicketsExactlyOnce() {
        val old = store()
        val generation = old.query(enable = true).generation
        val ticket = Ticket(Operation.profile, 101L)
        old.append(Batch(generation, emptyList(), 0, listOf(
            Boundary(ticket, true, clock), Boundary(ticket.copy(operation = Operation.backup), false, clock),
        )))
        val remote = DiagnosticRuntime(store(), {}, remote = true)
        remote.refresh(coldStart = true)
        assertTrue(old.query().rows.isEmpty())
        repeat(2) {
            val fresh = DiagnosticRuntime(store(), {}, remote = false)
            fresh.refresh(coldStart = true)
            val row = store().query().rows.single()
            assertEquals("operationInterrupted", row["event"])
            assertEquals(mapOf("profile" to mapOf("count" to 1, "maxMs" to -1)), row["tasks"])
            assertEquals(1, row["count"])
        }
    }

    @Test
    fun openCapacityAndClearFenceApplyEvenToDelayedBegin() {
        val disk = store()
        val generation = disk.query(enable = true).generation
        val batch = Batch(generation, emptyList(), 0, (1L..150L).map {
            Boundary(Ticket(Operation.probe, it), true, clock)
        })
        disk.append(batch)
        clock += 120_000
        assertEquals(128, disk.query().rows.single()["count"])
        assertEquals(22, disk.query().report["lost"])
        disk.query(clear = true)
        disk.append(batch)
        store().generation(newMainProcess = true)
        assertTrue(disk.query().rows.isEmpty())
        assertEquals(0, disk.query().report["lost"])
        disk.query(enable = false)
        disk.append(batch)
        assertFalse(File(folder, "summary").exists())
    }

    @Test
    fun memorySamplesAreCoarseProcessSpecificAndOnlyAtConsentedFlushes() {
        val disk = store()
        var calls = 0
        val main = DiagnosticRuntime(disk, {}, remote = false) { ++calls; 129L * 1024 }
        val remote = DiagnosticRuntime(store(), {}, remote = true) { ++calls; 65L * 1024 }
        fun record(runtime: DiagnosticRuntime) {
            runtime.queue.offer(ip, at = clock)
            runtime.queue.flush()
        }
        main.refresh()
        record(main)
        assertEquals(0, calls)
        main.query(true, false) { null }
        remote.refresh()
        repeat(5) { record(main); record(remote) }
        assertEquals(2, calls)
        clock += HOUR / 2
        record(main)
        assertEquals(3, calls)
        val rows = store().query().rows
        val primary = rows.single { it["event"] == "mainMemory" }
        val service = rows.single { it["event"] == "remoteMemory" }
        assertEquals(-1, primary["maxMs"])
        assertEquals(192, primary["peakMb"])
        assertEquals(2, primary["count"])
        assertEquals(128, service["peakMb"])
        assertFalse(rows.single { it["event"] == ip.name }.containsKey("peakMb"))
        main.query(false, false) { null }
        clock += HOUR
        record(main)
        record(remote) // Missing the broadcast still cannot sample with a revoked grant.
        assertEquals(3, calls)
        assertEquals(0L, disk.generation())
    }

    @Test
    fun failedMemoryProbeDoesNotLoseBusinessEvent() {
        val disk = store()
        val runtime = DiagnosticRuntime(disk, {}, remote = true) { error("not available") }
        runtime.query(true, false) { null }
        runtime.queue.offer(ip, at = clock)
        runtime.queue.flush()
        assertEquals(ip.name, disk.query().rows.single { it["event"] == ip.name }["event"])
    }

    @Test
    fun failedAtomicReplacementPreservesPreviousLedgerAndLossIsReported() {
        val disk = store()
        val queue = DiagnosticQueue({}, disk::append)
        queue.switchTo(disk.query(enable = true).generation)
        failRename = true
        queue.offer(ip, at = clock)
        queue.flush()
        assertEquals(1, queue.pendingLosses())
        assertFalse(File(folder, "pending").exists())
        assertTrue(disk.query().rows.isEmpty())
        failRename = false
        queue.flush()
        assertEquals(1, disk.query().report["lost"])
        File(folder, "summary").appendBytes(byteArrayOf(0))
        assertFails { disk.query() }
        disk.query(enable = false)
        assertEquals(0L, disk.generation())
    }
    @Test
    fun admittedTaskKeepsItsResultAndEndTogetherEvenWithFullSourceQueue() {
        val disk = store()
        val queue = DiagnosticQueue({}, disk::append)
        queue.switchTo(disk.query(enable = true).generation)
        val starts = (1L..16L).map { Boundary(Ticket(Operation.profile, it), true, clock) }
        starts.forEach(queue::boundary)
        queue.flush()
        clock += 61_000
        assertEquals(16, disk.query().rows.single()["count"])
        repeat(260) { queue.offer(DiagnosticEvent.ipSourceNetwork, at = clock) }
        starts.forEach {
            val finish = it.copy(begin = false, at = clock, result = Observation(DiagnosticEvent.profileFailed, clock))
            queue.boundary(finish)
            queue.boundary(finish)
        }
        queue.flush()
        val saved = disk.query()
        assertEquals(4, saved.report["lost"])
        assertEquals(16, saved.rows.single { it["event"] == "profileFailed" }["count"])
        assertFalse(saved.rows.any { it["event"] == "operationPending" })
        disk.generation(newMainProcess = true)
        assertFalse(disk.query().rows.any { it["event"] == "operationInterrupted" })
    }

    @Test
    fun endCannotRepopulateClearedRecordsAndAutoProviderChecksGeneration() {
        val batches = mutableListOf<Batch>()
        val queue = DiagnosticQueue({}, { batches.add(it) })
        queue.switchTo(4L)
        val start = Boundary(Ticket(Operation.providerRefresh, 9L), true, clock)
        queue.boundary(start)
        queue.switchTo(5L)
        queue.boundary(start.copy(begin = false, result = Observation(ip, clock)))
        queue.recordNative(4L, "providerAutoSuccess")
        queue.recordNative(0L, "providerAutoSuccess")
        queue.recordNative(5L, "exitCrash")
        queue.flush()
        assertTrue(batches.isEmpty())
        queue.recordNative(5L, "providerAutoFailed")
        queue.flush()
        assertEquals(DiagnosticEvent.providerAutoFailed, batches.single().items.single().event)
    }

    @Test
    fun missedOptInIsVisibleWithoutReplayingTheUnverifiedEvent() {
        val main = store()
        val service = DiagnosticRuntime(store(), {}, remote = true)
        service.refresh(coldStart = true)
        main.query(enable = true)
        assertTrue(service.mark("vpn_revoked", emptyMap()))
        assertTrue(service.shouldRefresh(1L))
        service.refresh(missedSignal = true)
        service.queue.flush()
        val rows = main.query().rows
        assertTrue(rows.any { it["event"] == "remoteCoverageGap" })
        assertTrue(rows.any { it["event"] == "remoteConfirmed" })
        assertFalse(rows.any { it["event"] == "vpnRevoked" })
        main.query(clear = true)
        assertTrue(main.query().rows.isEmpty())
        service.refresh(onDemand = true)
        assertTrue(main.query().rows.any { it["event"] == "remoteConfirmed" })
        main.query(enable = false)
        service.refresh(onDemand = true)
        assertTrue(main.query().rows.isEmpty())
    }

    @Test
    fun onDemandFlushExposesRemoteWriteLossAndReportsNoOldResult() {
        val disk = store()
        disk.query(enable = true)
        val remote = DiagnosticRuntime(store(), {}, remote = true)
        remote.refresh(coldStart = true)
        failRename = true
        remote.queue.offer(ip, at = clock)
        remote.queue.flush()
        failRename = false
        remote.refresh(onDemand = true)
        val state = disk.query()
        assertEquals(1, state.report["lost"])
        assertEquals(1, state.rows.single { it["event"] == "diagnosticWriteFailed" }["count"])
        assertFalse(state.rows.any { it["event"] == ip.name })
        remote.queue.offer(ip, at = clock)
        clock += 800
        remote.queue.flush()
        val rows = disk.query().rows
        val written = rows.single { it["event"] == "diagnosticWrite" }
        assertEquals(2, written["count"])
        assertTrue((written["maxMs"] as Int) > 0)
        assertEquals(1000, rows.single { it["event"] == "diagnosticQueue" }["maxMs"])
    }

    @Test
    fun retryTerminalAfterAtomicFailureClosesPersistedStartExactlyOnce() {
        val disk = store()
        val calls = mutableListOf<Runnable>()
        val session = DiagnosticRuntime(disk, { calls.add(it) }, remote = false)
        session.query(true, false) { null }
        val begin = Boundary(Ticket(Operation.backup, 81L), true, clock)
        val cancel = Boundary(Ticket(Operation.profile, 82L), true, clock)
        session.queue.boundary(begin)
        session.queue.boundary(cancel)
        calls.removeAt(0).run()
        clock += 61_000
        assertEquals(2, disk.query().rows.single { it["event"] == "operationPending" }["count"])
        failRename = true
        val end = begin.copy(begin = false, at = clock, result = Observation(DiagnosticEvent.backupFailed, clock))
        session.queue.boundary(end)
        session.queue.boundary(cancel.copy(begin = false, at = clock))
        calls.removeAt(0).run()
        assertTrue(calls.isEmpty())
        assertEquals(0, session.queue.pendingLosses())
        assertEquals(2, session.queue.pendingRetry()?.boundaries?.size)
        session.queue.boundary(end)
        failRename = false
        repeat(2) { session.query(null, false) { null } }
        assertNull(session.queue.pendingRetry())
        val restarted = store()
        restarted.generation(newMainProcess = true)
        val report = restarted.query()
        assertEquals(0, report.report["lost"])
        assertEquals(1, report.rows.single { it["event"] == "backupFailed" }["count"])
        assertEquals(1, report.rows.single { it["event"] == "diagnosticWriteFailed" }["count"])
        assertFalse(report.rows.any { it["event"] in listOf("operationPending", "operationInterrupted") })
    }

    @Test
    fun failedTerminalsStayBoundedAndNeverLeakAcrossClearOrDisable() {
        val session = DiagnosticRuntime(store(), {}, remote = false)
        for (clear in listOf(true, false)) {
            session.query(true, false) { null }
            failRename = true
            repeat(300) {
                val start = Boundary(Ticket(Operation.backup, it + 1L), true, clock)
                session.queue.boundary(start)
                session.queue.boundary(start.copy(begin = false, result = Observation(ip, clock)))
            }
            clock += 61_000
            repeat(2) {
                val view = session.query(null, false) { null }
                assertEquals(512, session.queue.pendingRetry()?.boundaries?.size)
                assertEquals(44, view["lost"])
                assertFalse(view["rows"].toString().contains("operationPending"))
            }
            failRename = false
            session.query(if (clear) null else false, clear) { null }
            session.queue.flush()
            assertNull(session.queue.pendingRetry())
            assertTrue(store().query().rows.isEmpty())
        }
    }

    @Test
    fun exitHistorySeparatesProcessSidesAndStreaksUseMaxRatherThanSum() {
        val disk = store()
        val gen = disk.query(enable = true).generation
        clock += 500
        disk.append(Batch(gen, listOf(
            Observation(DiagnosticEvent.profileStreak, clock, count = 4),
            Observation(DiagnosticEvent.profileStreak, clock, count = 2),
            Observation(DiagnosticEvent.probeGptPassed, clock, count = 30),
            Observation(DiagnosticEvent.probeGptPassed, clock, count = 2),
        ), 0))
        repeat(2) {
            val rows = store().query {
                listOf(Observation(DiagnosticEvent.exitCrash, clock), Observation(remoteExit(DiagnosticEvent.exitCrash), clock))
            }.rows
            assertEquals(1, rows.single { it["event"] == "exitCrash" }["count"])
            assertEquals(1, rows.single { it["event"] == "remoteExitCrash" }["count"])
            assertEquals(4, rows.single { it["event"] == "profileStreak" }["count"])
            assertEquals(32, rows.single { it["event"] == "probeGptPassed" }["count"])
        }
    }

    @Test
    fun singleProcessRuntimeObservesUnexpectedRestartWhileStayingMainProcess() {
        var wallClock = System.currentTimeMillis() - 60_000L
        val disk = DiagnosticStore(
            folder, "9.9.9", 42, wallClock - HOUR,
            replace = { staged, live ->
                Files.move(staged.toPath(), live.toPath(), StandardCopyOption.REPLACE_EXISTING)
            },
            now = { wallClock },
        )
        val runtime = DiagnosticRuntime(disk, {}, remote = false, observeStops = true) { 129L * 1024 }
        runtime.query(true, false) { null }
        assertFalse(runtime.shouldRefresh(50_000L))
        runtime.mark("vpn_service_dispatch", mapOf("action" to "stop", "state" to "RUNNING"))
        runtime.mark(
            "vpn_state_transition",
            mapOf("layer" to "remote_session", "old_state" to "RUNNING", "new_state" to "STOPPING", "error_code" to null),
        )
        runtime.mark(
            "vpn_state_transition",
            mapOf("layer" to "remote_session", "old_state" to "STOPPING", "new_state" to "STOPPED", "error_code" to null),
        )
        runtime.mark(
            "vpn_state_transition",
            mapOf("layer" to "remote_session", "old_state" to "STOPPED", "new_state" to "STARTING", "error_code" to null),
        )
        runtime.mark(
            "vpn_state_transition",
            mapOf("layer" to "remote_session", "old_state" to "STARTING", "new_state" to "RUNNING", "error_code" to null),
        )
        wallClock = System.currentTimeMillis() + 60_000L
        runtime.queue.flush()
        val rows = disk.query().rows
        assertEquals(1, rows.single { it["event"] == "vpnUnexpectedRestart" }["count"])
        assertEquals(192, rows.single { it["event"] == "mainMemory" }["peakMb"])
        assertFalse(rows.any { it["event"] == "remoteMemory" })
        assertFalse(rows.any { it["event"] == "remoteConfirmed" })
    }
}
