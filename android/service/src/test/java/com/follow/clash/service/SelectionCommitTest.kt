package com.follow.clash.service

import com.google.gson.JsonParser
import kotlinx.coroutines.runBlocking
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class SelectionCommitTest {
    private class Fixture {
        val committer = SelectionCommitter()
        val fence = SettingsFence(1, "RUNNING", "service", "revision")
        val b = SelectionIntent("b".repeat(32), "route", "B", 10)
        val c = SelectionIntent("c".repeat(32), "route", "C", 20)
        val original = RuntimeImage(2, "1".repeat(32), "2".repeat(64), """{"selected-map":{"route":"A"}}""")
        var image = original
        var active = true
        var stored = true
        var coreChoice = "A"
        var selector = false
        var operation = ""
        var writes = 0
        var reads = 0
        var saves = 0
        var skipReceipt = false
        var skipStatus = false
        var skipPreflight = false
        var reject = false
        var late = false

        suspend fun submit(command: SelectionIntent, query: Boolean = false) = committer.submit(
            fence, image, command, query, { active },
            core = { intent, epoch, write ->
                if (write) {
                    assertEquals(1L, epoch)
                    writes++
                    if (selector) assertEquals(intent.choice.isEmpty(), intent.restoreDefault)
                    if (reject) SelectionObservation("rejected", 1, "", "", "unknown member")
                    else {
                        operation = intent.id
                        coreChoice = intent.choice
                        if (late) active = false
                        if (skipReceipt) null else SelectionObservation("selected", 1, operation, coreChoice, "")
                    }
                } else {
                    reads++
                    if ((skipStatus && epoch != 0L) || (skipPreflight && epoch == 0L)) null
                    else SelectionObservation("observed", 1, operation, coreChoice, "", selector)
                }
            },
            persist = {
                saves++
                if (stored) image = it
                stored
            },
        )
    }

    @Test
    fun restoreSubscriptionDefaultSurvivesLostReceiptAndRollback() = runBlocking {
        val f = Fixture()
        val reset = SelectionIntent.parse(
            """{"id":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","group":"route","choice":"","seq":12,"restoreDefault":true}""",
        )
        assertTrue(reset.restoreDefault)
        f.skipReceipt = true
        assertEquals("selected", f.submit(reset)?.stage)
        assertEquals("", f.submit(reset, query = true)?.selection)
        assertEquals(1, f.writes)
        assertEquals("""{"route":""}""", f.image.confirmedChoices())
        f.skipReceipt = false
        f.selector = true
        f.stored = false
        assertEquals("rejected", f.submit(f.c)?.stage)
        assertEquals("", f.coreChoice)
        val failed = Fixture()
        failed.stored = false
        assertEquals("rejected", failed.submit(reset)?.stage)
        assertEquals("A", failed.coreChoice)
        assertEquals(failed.original, failed.image)
    }

    @Test
    fun lostGoReplyAndLostBinderReplyAreReconciledWithoutAnotherUnfix() = runBlocking {
        val f = Fixture()
        f.skipReceipt = true
        val unfix = f.b.copy(choice = "")
        assertEquals("selected", f.submit(unfix)?.stage)
        assertEquals("", f.submit(unfix, query = true)?.selection)
        assertEquals(3, f.reads)
        assertEquals(1, f.writes)
        assertEquals(1, f.saves)
        assertEquals("""{"route":""}""", f.image.confirmedChoices())
    }

    @Test
    fun unconfirmedWriteCannotReplaceTheArchiveAndLateBCannotOverrideC() = runBlocking {
        val f = Fixture()
        f.skipReceipt = true
        f.skipStatus = true
        assertNull(f.submit(f.b))
        assertEquals(f.original, f.image)
        f.skipStatus = false
        assertEquals("selected", f.submit(f.c)?.stage)
        assertNull(f.submit(f.b, true))
        assertNull(f.submit(f.b))
        assertEquals("C", f.coreChoice)
        assertEquals(20L, f.committer.floor(f.fence))
        assertEquals(2, f.writes)
        assertEquals(1, f.saves)
    }

    @Test
    fun lostPreflightSupersedesOldTapAndSameValueCompensationNeverRepeatsUnfix() = runBlocking {
        val f = Fixture()
        f.skipPreflight = true
        assertNull(f.submit(f.c))
        f.skipPreflight = false
        assertNull(f.submit(f.b))
        assertNull(f.submit(f.c, true))
        assertEquals(0, f.writes)
        f.stored = false
        f.coreChoice = ""
        assertEquals("rejected", f.submit(f.b.copy(seq = 21, choice = ""))?.stage)
        assertEquals(1, f.writes)
    }

    @Test
    fun operationIdentityAndLiveChoiceAreBothRequiredForReadback() = runBlocking {
        val f = Fixture()
        assertEquals("selected", f.submit(f.b)?.stage)
        f.operation = f.c.id
        assertNull(f.submit(f.b, true))
        f.operation = f.b.id
        f.coreChoice = "A"
        assertNull(f.submit(f.b, true))
        assertEquals(1, f.writes)
    }

    @Test
    fun rejectionAndInvalidatedOwnerDoNotConfirmAnything() = runBlocking {
        val f = Fixture()
        f.reject = true
        assertEquals("rejected", f.submit(f.b)?.stage)
        assertEquals("rejected", f.submit(f.b, true)?.stage)
        f.reject = false
        f.late = true
        assertNull(f.submit(f.c))
        assertEquals(0, f.saves)
        assertEquals(f.original, f.image)
    }

    @Test
    fun rejectedStorageNeedsVerifiedGoCompensation() = runBlocking {
        val f = Fixture()
        f.stored = false
        assertEquals("rejected", f.submit(f.b)?.stage)
        assertEquals("A", f.coreChoice)
        assertEquals(2, f.writes)
        assertEquals(f.original, f.image)
    }

    @Test
    fun sameDocumentAndOwnerCanRestoreChoiceButOtherLifetimesCannot() {
        val f = Fixture()
        val b = f.original.selected(f.b)
        val c = b.selected(f.c.copy(seq = 1))
        assertEquals("""{"route":"C"}""", f.original.withConfirmedChoices(c).confirmedChoices())
        assertEquals(2, JsonParser.parseString(c.setup).asJsonObject
            .getAsJsonObject("selection-revisions").get("route").asInt)
        for (unrelated in listOf(
            c.copy(owner = "3".repeat(32)), c.copy(profileId = 9), c.copy(digest = "4".repeat(64)),
        )) assertEquals("{}", f.original.withConfirmedChoices(unrelated).confirmedChoices())
    }

    @Test
    fun selectionFenceAllowsStoppedAndPausedButNotANewSessionOrInFlightSetup() {
        val gate = SettingsGate()
        for (state in listOf("STOPPED", "PAUSED", "RUNNING", "STARTING", "STOPPING")) {
            val fence = SettingsFence(if (state == "STOPPED") 0 else 7, state, "app", "version")
            val request = SettingsRequest(fence, "selection", "{}")
            assertEquals(state in listOf("STOPPED", "PAUSED", "RUNNING"), gate.permits(request, fence, false))
            assertFalse(gate.permits(request, fence.copy(epoch = "new"), false))
            val ticket = gate.begin()
            assertFalse(gate.permits(request, fence, false))
            assertTrue(gate.finish(ticket))
        }
        assertTrue(isCoreConfigMutation(settingsCoreCommand("selectionCommit", "{}", "blocked")))
    }
}
