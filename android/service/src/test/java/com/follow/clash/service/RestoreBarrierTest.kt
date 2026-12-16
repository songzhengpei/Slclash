package com.follow.clash.service

import com.follow.clash.service.models.SessionSnapshot
import com.follow.clash.service.models.SessionState
import java.io.File
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFails
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class RestoreBarrierTest {
    private fun files(run: (File) -> Unit) {
        val home = Files.createTempDirectory("restore-gate").toFile().canonicalFile
        try { run(home) } finally { home.deleteRecursively() }
    }

    @Test fun receiptInvalidatesOldAndDuringRestoreFencesEvenAfterRebind() = files { home ->
        val marker = File(home, ".restore-pending").apply { mkdir() }
        for (state in listOf(SessionState.STOPPED, SessionState.PAUSED, SessionState.RUNNING)) {
            val gate = SettingsGate()
            val snapshot = SessionSnapshot(3, state, 10)
            fun fresh(instance: String = "one") = checkNotNull(gate.read(snapshot, instance, 5))
            val before = fresh()
            val exposed = before.exposedForRestore(true)
            val request = SettingsRequest(exposed, "prepareRestore", before.configRevision)
            assertFalse(gate.prepareRestore(request, fresh("two"), marker, false))
            assertFalse(gate.prepareRestore(request, fresh(), marker, true))
            assertTrue(gate.prepareRestore(request, fresh(), marker, false))
            assertFalse(gate.prepareRestore(request, fresh(), marker, false))
            for (stale in listOf(before, exposed, fresh().exposedForRestore(true))) {
                val write = SettingsRequest(stale, "profileSetup", "")
                assertFalse(gate.permits(write, fresh(), false))
                assertFalse(gate.permits(write, fresh("two"), false))
            }
            assertTrue(gate.permits(SettingsRequest(fresh(), "profileSetup", ""), fresh(), false))
        }
    }

    @Test fun transitioningActiveMutationOrLateReceiptCannotAdmitImport() = files { home ->
        val gate = SettingsGate()
        val marker = File(home, ".restore-pending")
        val snapshot = SessionSnapshot(7, SessionState.RUNNING, 42)
        val fence = checkNotNull(gate.read(snapshot, "one", 2))
        val request = SettingsRequest(fence.exposedForRestore(true), "prepareRestore", fence.configRevision)
        assertFalse(gate.prepareRestore(request, fence, marker, false))
        marker.mkdir()
        for (state in listOf(SessionState.STARTING, SessionState.STOPPING)) {
            val busy = fence.copy(state = state)
            assertFalse(gate.prepareRestore(request.copy(expected = busy.exposedForRestore(true)), busy, marker, false))
        }
        val late = gate.begin()
        assertFalse(gate.prepareRestore(request, fence, marker, false))
        assertTrue(gate.finish(late))
        val next = checkNotNull(gate.read(snapshot, "one", 2))
        val updated = request.copy(expected = next.exposedForRestore(true), data = next.configRevision)
        assertTrue(gate.prepareRestore(updated, next, marker, false))
        assertFalse(gate.finish(late))
        assertFalse(gate.claimColdCleanup())
    }

    @Test fun coldRecoveryRequiresJournalResolutionAndLegacyStartCannotCrossImport() = files { home ->
        assertFalse(shouldDispatchVpnProcessRecovery(true, restoring = true))
        assertFalse(shouldDispatchVpnProcessRecovery(false, restoring = false))
        assertTrue(shouldDispatchVpnProcessRecovery(true, restoring = false))
        val store = RuntimeVersions(home, File(home, "versions"))
        val legacy = QuickSetupPayload("{}", "{}")
        assertEquals(legacy, store.prepare(legacy))
        File(home, ".provider-generations").mkdir()
        assertFails { store.prepare(legacy) }
        val gate = SettingsGate()
        assertTrue(gate.claimColdCleanup())
        assertFalse(gate.claimColdCleanup())
    }

    @Test fun pausedSessionCannotReopenAReplacedSourceWithoutANewCandidate() = files { home ->
        val store = RuntimeVersions(home, File(home, "versions")) { from, to ->
            Files.move(from.toPath(), to.toPath(), StandardCopyOption.REPLACE_EXISTING)
        }
        val source = File(home, "original").apply { writeText("A") }
        val marker = File(home, ".runtime-owners/7").apply { parentFile!!.mkdirs() }
        val previous = RuntimeImage(7, "a".repeat(32), settingsDigest(source), "{}")
        marker.writeText(previous.owner)
        store.select(7, previous.owner)
        store.promote(previous, source)
        val active = previous.payload("{}")
        assertTrue(store.mayActivate(null, active, false))
        assertFalse(store.mayActivate(null, active, true))
        val next = previous.copy(owner = "b".repeat(32))
        marker.writeText(next.owner)
        assertFalse(store.mayActivate(null, active, false))
        assertFalse(store.mayActivate(previous, active, false))
        marker.writeText(previous.owner) // journal undo
        assertTrue(store.mayActivate(null, active, false))
        marker.writeText(next.owner)
        store.select(7, next.owner)
        assertFalse(store.mayActivate(null, active, false))
        assertFalse(store.mayActivate(next, active, true))
        assertTrue(store.mayActivate(next, active, false))
    }

    @Test fun cleanupIsBoundedAndRequiresAProvenCurrentVersion() = files { home ->
        fun write(path: String, data: String) = File(home, path).apply {
            parentFile!!.mkdirs()
            writeText(data)
        }
        val owner = "c".repeat(32)
        val old = "a".repeat(32)
        val current = "b".repeat(32)
        val key = "d".repeat(32)
        val cache = "profiles/providers/7"
        val legacy = write("$cache/proxies/$key", "legacy")
        val retired = write("$cache/$old/rules/$key", "old")
        val live = write("$cache/$current/proxies/$key", "new")
        val unknown = write("$cache/other/file", "not a managed cache")
        val extra = write("$cache/$old/proxies/unknown.txt", "unowned")
        write(".provider-generations/7", current)
        write(".runtime-owners/7", owner)
        val versions = File(home, "versions")
        fun collect(version: String? = null, limit: Int = 256) =
            retireProviderCaches(home, versions, version, limit) { 0 }
        collect()
        val index = write("versions/7/confirmed.json", """{"owner":"$owner","cacheGeneration":"$old"}""")
        collect()
        index.writeText("""{"owner":"$owner","cacheGeneration":"$current","version":"7:current"}""")
        collect("7:previous")
        collect(limit = 0)
        val marker = File(home, ".restore-pending").apply { mkdir() }
        collect()
        assertTrue(marker.delete())
        val journal = write("versions/publishing.json", "{}")
        collect()
        assertTrue(journal.delete())
        assertTrue(legacy.exists() && retired.exists())
        collect("7:current")
        collect("7:current")
        assertFalse(legacy.exists() || retired.exists())
        assertEquals("new", live.readText())
        assertTrue(extra.exists() && unknown.exists())
    }
}
