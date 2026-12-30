package com.follow.clash.service

import com.follow.clash.service.models.SessionSnapshot
import com.follow.clash.service.models.SessionState
import com.follow.clash.service.modules.PhysicalNetworkSnapshot
import com.follow.clash.service.models.ServiceErrorCode
import com.google.gson.JsonObject
import java.io.File
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.security.MessageDigest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFails
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class RuntimeVersionsTest {
    private class Fixture(base: File) {
        val home = File(base, "files").apply { mkdirs() }
        val root = File(base, "versions")
        val compatibility = File(home, "config.yaml")
        val marker = File(home, ".runtime-owners/12")
        val owner = "a".repeat(32)
        val ticket = SettingsFence(7, "RUNNING", "remote:2:3", "ticket")
        val init = """{"version":35}"""
        val a = image("A")
        val b = image("B")

        init {
            marker.parentFile!!.mkdirs()
            marker.writeText(owner)
        }

        fun image(text: String): RuntimeImage {
            val digest = MessageDigest.getInstance("SHA-256").digest(text.toByteArray())
                .joinToString("") { "%02x".format(it) }
            return RuntimeImage(12L, owner, digest, """{"selected":"$text"}""")
        }

        fun store(inject: (File) -> Unit = {}) = RuntimeVersions(home, root) { source, target ->
            inject(target)
            Files.move(source.toPath(), target.toPath(), StandardCopyOption.REPLACE_EXISTING)
        }

        fun candidate(text: String, settings: Boolean = false): RuntimeCandidate {
            val source = File(home, "from-dart").apply { writeText(text) }
            val image = image(text)
            val versions = store()
            versions.select(image.profileId, image.owner)
            val stage = versions.stage(image, source)
            source.delete()
            return RuntimeCandidate(image, stage, ticket, settings)
        }

        fun installA() {
            val candidate = candidate("A")
            candidate.publish(store(), "ticket", false, true, { true }, { true })
            candidate.staged.delete()
        }

        fun verifyA() {
            assertEquals("A", compatibility.readText())
            assertEquals(a, store().latest(12, owner))
            assertEquals(a.payload(init), store().prepare(a.payload(init)))
        }
    }

    private fun files(test: Fixture.() -> Unit) {
        val base = Files.createTempDirectory("versions").toFile().canonicalFile
        try {
            Fixture(base).test()
        } finally {
            base.deleteRecursively()
        }
    }

    @Test fun pausedResumeBindsOriginalWifiToFinalArchiveEvenWhenDegraded() = files {
        installA()
        val running = SessionSnapshot(7, SessionState.RUNNING, 123)
        val config = SmartPauseConfig(true, listOf("10.2.0.0/16"))
        val wifi = PhysicalNetworkSnapshot(1, 90, "wifi", listOf("10.2.0.8"), emptyList())
        val pending = candidate("B").copy(image = b.copy(degraded = true),
            receipt = ticket.copy(state = SessionState.PAUSED))
        val witness = requireNotNull(ManualResumeStamp.capture(running.copy(state = SessionState.PAUSED),
            pending.image.version, config, 9, wifi, null))
        val original = ManualResumeBinding(witness, pending.image.version)
        pending.publish(store(), "ticket", false, true, { true }) { durable ->
            assertEquals(a, durable)
            val saved = requireNotNull(original.rebindForVersion(running, durable.version, config, 9, true))
            assertTrue(saved.stamp.continues(ManualResumeStamp.capture(running, a.version, config, 9, wifi, null)))
            assertFalse(saved.stamp.continues(ManualResumeStamp.capture(
                running, a.version, config, 9, wifi.copy(networkId = 91), null)))
            true
        }
        verifyA()
    }

    @Test
    fun choiceUpdatesOnlyTheIndexAndSurvivesBothRestartEntrypoints() = files {
        installA()
        val b = a.selected(SelectionIntent("b".repeat(32), "route", "B", 7))
        val touched = mutableListOf<String>()
        store { touched.add(it.name) }.updateSelection(a, b) { true }
        assertEquals(listOf("publishing.json", "confirmed.json"), touched)
        assertEquals("A", compatibility.readText())
        assertEquals(b.payload(init), store().prepare(b.payload(init)))
        assertEquals(b.payload(init), store().prepare(QuickSetupPayload(init, "{}"), 12))
        assertEquals("""{"route":"B"}""", store().latest(12).confirmedChoices())
        val c = b.selected(SelectionIntent("c".repeat(32), "route", "C", 8))
        assertFails { store().updateSelection(b, c) { false } }
        assertEquals(b, store().latest(12))
        assertFails { store().prepare(c.payload(init)) }
        assertFails { store().updateSelection(a, c) { true } }
    }

    @Test
    fun interruptedChoiceUsesOnlyTheGrantedIndexAndNeverRewritesYaml() = files {
        installA()
        val next = a.selected(SelectionIntent("b".repeat(32), "route", "B", 4))
        val snapshot = File(root.parentFile, "crash")
        store().updateSelection(a, next) {
            root.copyRecursively(snapshot)
            true
        }
        for (expected in listOf(a, next)) {
            snapshot.copyRecursively(root, overwrite = true)
            store().recover(expected.version)
            assertEquals(expected, store().latest(12))
            assertEquals("A", compatibility.readText())
        }
    }

    @Test
    fun stoppedAndPausedChoicesSurviveRecompositionWithoutPromotingPendingSetup() = files {
        installA()
        val oldIntent = SelectionIntent("a".repeat(32), "route", "A", 2)
        val confirmed = a.selected(oldIntent)
        store().updateSelection(a, confirmed) { true }
        val pending = a.copy(setup = """{"test-url":"new","selected-map":{"route":"A"}}""")
            .withConfirmedChoices(confirmed)
        val base = requireNotNull(pending.durableSelectionBase(store().indexed(12, owner)))
        assertEquals(confirmed, base)
        val newIntent = SelectionIntent("b".repeat(32), "route", "B", 3)
        val next = base.selected(newIntent)
        store().updateSelection(base, next) { true }
        val quick = store().prepare(QuickSetupPayload(init, "{}"), 12)
        val sticky = store().prepare(next.payload(init))
        assertEquals(next.payload(init), quick)
        assertEquals(quick, sticky)
        assertFalse(quick.setupParamsJson.contains("test-url"))
        val rebuilt = pending.withConfirmedChoices(store().latest(12))
        assertEquals("""{"route":"B"}""", rebuilt.confirmedChoices())
        assertTrue(rebuilt.setup.contains("test-url"))
        assertEquals(rebuilt, pending.selected(newIntent))
        assertEquals(null, b.durableSelectionBase(next))
        assertEquals("{}", b.withConfirmedChoices(next).confirmedChoices())
        assertEquals("""{"route":"B"}""", b.withConfirmedChoices(next, a.digest).confirmedChoices())
        assertEquals("{}", b.copy(owner = "f".repeat(32)).withConfirmedChoices(next, a.digest).confirmedChoices())
    }

    @Test
    fun degradedRuntimeUsesLiveGroupsAndLeavesTheConfirmedChoiceUntouched() = files {
        installA()
        val first = SelectionIntent("a".repeat(32), "route", "A", 1)
        val confirmed = a.selected(first)
        val versions = store()
        versions.updateSelection(a, confirmed) { true }
        val degraded = candidate("B").copy(image = b.copy(degraded = true))
        val gate = SettingsGate()
        degraded.publish(versions, "ticket", false, true, { true }) { durable ->
            gate.publishSelectionRuntime(degraded.image)
            durable == confirmed
        }
        val live = requireNotNull(gate.liveOverlay())
        assertEquals(b.digest, live.digest)
        assertEquals("{}", live.confirmedChoices())
        assertEquals(null, live.durableSelectionBase(confirmed))
        assertEquals(null, live.copy(digest = a.digest).durableSelectionBase(confirmed))
        val chosen = live.selected(first.copy(id = "b".repeat(32), choice = "B", seq = 2))
        gate.publishSelectionRuntime(chosen)
        assertEquals("""{"route":"B"}""", gate.liveOverlay()?.confirmedChoices())
        assertEquals(confirmed, store().latest(12))
        assertEquals("""{"route":"A"}""", store().latest(12).confirmedChoices())
        assertEquals(null, SettingsGate().liveOverlay())
        val revision = requireNotNull(gate.read(
            com.follow.clash.service.models.SessionSnapshot.stopped(), "instance", 2,
        )).configRevision
        val attempt = gate.begin()
        gate.finish(attempt)
        assertFails { gate.liveOverlay() }
        gate.retainSelectionRuntime(revision)
        assertEquals(chosen, gate.liveOverlay())
        gate.publishSelectionRuntime(null)
        assertEquals(null, gate.liveOverlay())
    }

    @Test
    fun replayOfCompleteArchiveCanLoseProvidersWithoutChangingDigest() = files {
        installA()
        val gate = SettingsGate()
        val applied = CandidateOutcome("applied", "", "none")
        gate.isolateSelectionRuntime()
        val ticket = gate.begin()
        assertTrue(gate.finish(ticket))
        assertFails { gate.liveOverlay() }
        assertFalse(gate.confirmReplay(a, applied.copy(degraded = true), operational = true))
        val live = requireNotNull(gate.liveOverlay())
        assertEquals(a.copy(degraded = true), live)
        assertEquals(a.version, live.version)
        assertNull(live.durableSelectionBase(a))
        gate.publishSelectionRuntime(live.selected(SelectionIntent("a".repeat(32), "route", "B", 1)))
        assertEquals("""{"route":"B"}""", gate.liveOverlay()?.confirmedChoices())
        verifyA()
        assertTrue(gate.confirmReplay(a, applied, operational = true))
        assertNull(gate.liveOverlay())
        verifyA()
    }

    @Test
    fun unconfirmedReplayCannotFallThroughToTheCompleteArchive() = files {
        val gate = SettingsGate()
        val applied = CandidateOutcome("applied", "", "none")
        val failed = CandidateOutcome("listeners", "failed", "failed")
        for ((reply, operational) in listOf(null to true, failed to true, applied to false)) {
            gate.publishSelectionRuntime(null)
            assertFalse(gate.confirmReplay(a, reply, operational))
            assertFails { gate.liveOverlay() }
            val ticket = gate.begin()
            assertTrue(gate.finish(ticket))
            gate.retainSelectionRuntime(ticket)
            assertFails { gate.liveOverlay() }
            assertTrue(gate.confirmReplay(a, applied, operational = true))
            assertNull(gate.liveOverlay())
        }
    }

    @Test
    fun sameBytesCanLoseProvidersOnApplyAndQuickSetup() = files {
        installA()
        val first = SelectionIntent("a".repeat(32), "route", "A", 1)
        val complete = a.selected(first)
        store().updateSelection(a, complete) { true }
        val live = complete.copy(degraded = true)
        assertEquals(complete.version, live.version)
        val gate = SettingsGate()
        candidate("A").copy(image = live).publish(store(), "ticket", false, true, { true }) {
            it == complete
        }
        gate.publishSelectionRuntime(live)
        assertEquals(live, gate.liveOverlay())
        val temporary = live.selected(first.copy(choice = "B", seq = 2))
        gate.publishSelectionRuntime(temporary)
        assertEquals("""{"route":"B"}""", gate.liveOverlay()?.confirmedChoices())
        assertNull(temporary.durableSelectionBase(complete))
        assertEquals("{}", a.withConfirmedChoices(temporary).confirmedChoices())
        assertEquals("""{"route":"A"}""", a.withConfirmedChoices(store().latest(12)).confirmedChoices())

        val restored = store().prepare(complete.payload(init))
        assertTrue(restored.setupWithTicket("one").contains("slclash-degraded-ticket"))
        assertEquals(complete.setup, restored.setupParamsJson)
        gate.publishSelectionRuntime(restored.degradedReply("slclash-degraded:one", "one"))
        assertEquals(live, gate.liveOverlay())
        assertNull(restored.degradedReply("slclash-degraded:one", "two"))
        assertNull(restored.degradedReply(null, "one"))
        assertNull(restored.degradedReply("invalid config", "one"))
        gate.publishSelectionRuntime(restored.degradedReply("", "two"))
        assertNull(gate.liveOverlay())
        val legacy = QuickSetupPayload(init, "{}")
        assertEquals("{}", legacy.setupWithTicket("one"))
        assertNull(legacy.degradedReply("slclash-degraded:one", "one"))
    }

    @Test
    fun firstDegradedArchiveExcludesPreActivationTaps() = files {
        val live = b.copy(degraded = true)
        val temporary = live.selected(SelectionIntent("c".repeat(32), "route", "C", 1))
        val pending = candidate("B").copy(image = live).withSelection(temporary)
        assertEquals(temporary, pending.selectionImage)
        pending.publish(store(), "ticket", false, true, { true }) { it == live }
        assertEquals(live, store().latest(12))
        assertNull(temporary.durableSelectionBase(store().latest(12)))
        assertEquals("{}", store().prepare(live.payload(init)).versionedImage().confirmedChoices())
    }

    @Test
    fun legacySetupDoesNotForceAnUnboundChoice() = files {
        val legacy = QuickSetupPayload(init, """{"selected-map":{"route":"B"},"test-url":"url"}""")
        assertEquals("""{"test-url":"url"}""", store().prepare(legacy).setupParamsJson)
    }

    @Test
    fun receiptDoesNotCommitBeforeListenerAndSettingsSync() = files {
        installA()
        val candidate = candidate("B", true)
        assertFails { candidate.publish(store(), "ticket", false, true, { true }, { true }) }
        assertFails { candidate.publish(store(), "ticket", true, false, { true }, { true }) }
        assertFails { candidate.publish(store(), "newer", true, true, { true }, { true }) }
        assertFails { candidate.publish(store(), "ticket", true, true, { false }, { true }) }
        verifyA()
        candidate.publish(store(), "ticket", true, true, { true }, { true })
        assertEquals(b, store().latest(12))
        assertEquals("B", compatibility.readText())
    }

    @Test
    fun ownerRevocationDuringPromotionRestoresPreviousVersion() = files {
        installA()
        val candidate = candidate("B")
        var checks = 0
        var bound = false
        assertFails {
            candidate.publish(store(), "ticket", false, true, { ++checks == 1 }, { bound = true; true })
        }
        assertFalse(bound)
        verifyA()
    }

    @Test
    fun archiveCompatibilitySelectorAndCheckpointFailuresKeepA() = files {
        installA()
        val candidate = candidate("B")
        for (name in listOf("$owner.${b.digest}.yaml", "config.yaml", "confirmed.json", "checkpoint")) {
            var injected = false
            val failing = store { target ->
                if (!injected && target.name == name) {
                    injected = true
                    error("injected replacement failure")
                }
            }
            assertFails {
                failing.promote(b, candidate.staged) {
                    injected = true
                    false
                }
            }
            assertTrue(injected)
            verifyA()
        }
        assertFalse(baseHasTemporaryFiles(home))
        assertFalse(baseHasTemporaryFiles(root))
    }

    private fun baseHasTemporaryFiles(dir: File) =
        dir.walkTopDown().any { it.isFile && (it.name.endsWith(".tmp") || it.name == ".runtime-previous") }

    @Test
    fun restartedServiceUsesCheckpointBytesAndExactSetupInsteadOfGlobalPath() = files {
        installA()
        val old = a.payload(init)
        val candidate = candidate("B")
        store().promote(b, candidate.staged)
        compatibility.writeText("unconfirmed")
        assertEquals(old, store().prepare(old))
        assertEquals("A", compatibility.readText())
        assertFails { store().prepare(old.copy(setupParamsJson = b.setup)) }
        val tile = QuickSetupPayload(init, """{"selected":"unconfirmed"}""")
        assertFails { store().prepare(tile) }
        assertFails { store().prepare(tile, 99) }
        assertEquals(b.payload(init), store().prepare(tile, 12))
        assertEquals("B", compatibility.readText())
    }

    @Test
    fun rejectedOtherSubscriptionAndReusedNumericIdCannotFallback() = files {
        installA()
        val other = File(home, ".runtime-owners/13").apply { writeText("c".repeat(32)) }
        store().select(13, other.readText())
        assertFails { store().prepare(a.payload(init)) }
        assertFails { store().latest(12, owner) }
        assertFails { store().latest(13, other.readText()) }
        store().select(12, owner)
        assertEquals("A", store().stage(store().latest(12, owner)).readText())
        marker.delete()
        assertFails { store().prepare(a.payload(init)) }
        marker.writeText("b".repeat(32))
        assertFails { store().latest(12, owner) }
        assertFails { store().stage(a) }
        assertFails { store().prepare(a.payload(init)) }
    }

    @Test
    fun corruptArchiveOrChangedCandidateNeverUsesCompatibilityAsProof() = files {
        installA()
        val candidate = candidate("B")
        candidate.staged.writeText("changed")
        assertFails { store().promote(b, candidate.staged) }
        verifyA()
        File(root, "12/$owner.${a.digest}.yaml").writeText("changed")
        assertFails { store().prepare(a.payload(init)) }
        assertFails { store().latest(12) }
        assertEquals("A", compatibility.readText())
    }

    @Test
    fun onlyValidCorrelatedGoResultsAreHandled() {
        fun reply(stage: String, message: String, rollback: String) = JsonObject().apply {
            addProperty("id", "ticket")
            addProperty("method", "applyCandidate")
            addProperty("code", 0)
            addProperty("data", JsonObject().apply {
                addProperty("stage", stage)
                addProperty("message", message)
                addProperty("rollback", rollback)
            }.toString())
        }.toString()
        val ok = reply("applied", "", "none")
        assertEquals(CandidateOutcome("applied", "", "none"), candidateOutcome(ok, "ticket"))
        assertNull(candidateOutcome(ok, "other"))
        assertNull(candidateOutcome(reply("applied", "error", "none"), "ticket"))
        assertNull(candidateOutcome(reply("parse", "", "none"), "ticket"))
        assertNull(candidateOutcome(reply("applied", "", "failed"), "ticket"))
        assertEquals("restored", candidateOutcome(reply("listeners", "busy", "restored"), "ticket")?.rollback)
    }

    @Test
    fun onlyOriginalStoppedProfileCanRetryAfterFailedCoreRollback() = files {
        val request = SettingsRequest(ticket.copy(state = "STOPPED"), "profileSetup", "{}")
        val failure = CandidateOutcome("dependencies", "empty provider", "failed")
        assertTrue(permitsProfileRetry(request, failure))
        assertFalse(permitsProfileRetry(request.copy(expected = ticket), failure))
        assertFalse(permitsProfileRetry(request.copy(operation = "profileFallback"), failure))
        assertFalse(permitsProfileRetry(request, CandidateOutcome("applied", "", "none")))
    }

    @Test
    fun listenerRetryRequiresOriginalOwnerAndSuccessfulPhysicalCleanup() = files {
        val stopped = ticket.copy(state = "STOPPED")
        val first = candidate("B").copy(receipt = stopped)
        val collision = ServiceErrorCode.PROXY_LISTENER_START_FAILED
        assertTrue(permitsListenerRetry(first, stopped, collision, true, true, a))
        assertFalse(permitsListenerRetry(first.copy(fallback = true), stopped, collision, true, true, a))
        assertFalse(permitsListenerRetry(first, stopped, collision, false, true, a))
        assertFalse(permitsListenerRetry(first, stopped, collision, true, false, a))
        assertFalse(permitsListenerRetry(first, stopped, ServiceErrorCode.TUN_START_FAILED, true, true, a))
        assertFalse(permitsListenerRetry(first, ticket, collision, true, true, a))
        assertFalse(permitsListenerRetry(first, stopped.copy(configRevision = "other"), collision, true, true, a))
        assertFalse(permitsListenerRetry(first, stopped, collision, true, true, a.copy(profileId = 13)))
        assertFalse(permitsListenerRetry(first, stopped, collision, true, true, a.copy(owner = "b".repeat(32))))
        assertFalse(permitsListenerRetry(first, stopped, collision, true, true, b))
    }

    @Test
    fun compatibilityReplacementAfterAcceptanceIsNotOverwritten() = files {
        installA()
        val accepted = candidate("B", true).copy(baseDigest = store().baseline())
        compatibility.writeText("other writer")
        assertFails { accepted.publish(store(), "ticket", true, true, { true }, { true }) }
        assertEquals("other writer", compatibility.readText())
        assertEquals(a, store().latest(12))
    }

    @Test
    fun restartBetweenPublicationAndAcknowledgementChecksDurableGrant() = files {
        installA()
        val accepted = candidate("B")
        val crashHome = File(home.parentFile, "crash-files")
        val crashRoot = File(home.parentFile, "crash-versions")
        val grantedHome = File(home.parentFile, "granted-files")
        val grantedRoot = File(home.parentFile, "granted-versions")
        store().promote(b, accepted.staged) {
            // Snapshot the actual files while the new index is live but the
            // acknowledgement has not yet returned to the publisher.
            home.copyRecursively(crashHome)
            root.copyRecursively(crashRoot)
            home.copyRecursively(grantedHome)
            root.copyRecursively(grantedRoot)
            true
        }
        fun restart(files: File, versions: File) = RuntimeVersions(files, versions) { source, target ->
            Files.move(source.toPath(), target.toPath(), StandardCopyOption.REPLACE_EXISTING)
        }
        val interrupted = restart(crashHome, crashRoot)
        interrupted.recover(a.version)
        assertEquals("A", File(crashHome, "config.yaml").readText())
        assertEquals(a, interrupted.latest(12))
        assertFalse(File(crashRoot, "publishing.json").exists())
        val committed = restart(grantedHome, grantedRoot)
        committed.recover(b.version)
        assertEquals("B", File(grantedHome, "config.yaml").readText())
        assertEquals(b, committed.latest(12))
        assertFalse(File(grantedRoot, "publishing.json").exists())
    }

    @Test
    fun explicitDegradationIsRecoverableAloneButNeverReplacesCompleteVersion() = files {
        val degraded = candidate("B").copy(image = b.copy(degraded = true))
        degraded.publish(store(), "ticket", false, true, { true }) { it == degraded.image }
        assertTrue(store().latest(12).degraded)
        installA()
        degraded.publish(store(), "ticket", false, true, { true }) { it == a }
        verifyA()
        assertFalse(store().latest(12).degraded)
    }

    @Test
    fun onlyCorrelatedPostInstallFailuresCanReplayTheDurableImage() = files {
        val c = candidate("C")
        val request = SettingsRequest(ticket, "profileSetup", "{}", profileId = 12, profileOwner = owner)
        val failed = CandidateOutcome("dependencies", "empty provider", "failed")
        for (operation in listOf("profileSetup", "setupConfig", "updateConfig")) {
            val owned = request.copy(operation = operation)
            assertTrue(permitsRuntimeReplay(owned, c, failed))
            assertTrue(permitsRuntimeReplay(owned, c, failed.copy(stage = "listeners")))
        }
        assertFalse(permitsRuntimeReplay(request.copy(operation = "sync"), c, failed))
        assertFalse(permitsRuntimeReplay(request.copy(profileId = 13), c, failed))
        assertFalse(permitsRuntimeReplay(request.copy(profileOwner = "b".repeat(32)), c, failed))
        assertFalse(permitsRuntimeReplay(request.copy(expected = ticket.copy(configRevision = "other")), c, failed))
        val stopped = ticket.copy(state = "STOPPED")
        assertFalse(permitsRuntimeReplay(request.copy(expected = stopped), c.copy(receipt = stopped), failed))
        assertFalse(permitsRuntimeReplay(request, c, failed.copy(stage = "parse")))
        assertFalse(permitsRuntimeReplay(request, c, failed.copy(rollback = "restored")))
        assertFalse(permitsRuntimeReplay(request, c, failed.copy(rollback = "none")))
    }

    @Test
    fun unacknowledgedArchiveCannotBeRecoveredFromAnInMemoryPreference() = files {
        installA()
        val uncommitted = candidate("B")
        assertFails { store().promote(b, uncommitted.staged) { false } }
        assertTrue(File(root, "12/$owner.${b.digest}.yaml").isFile)
        assertFails { store().prepare(b.payload(init)) }
        verifyA()
        // The setup parameters also have to match even if the YAML is identical.
        val changed = a.copy(setup = """{"selected":"unacknowledged"}""")
        assertFails { store().promote(changed, store().stage(a)) { false } }
        assertFails { store().prepare(changed.payload(init)) }
        verifyA()
    }

    @Test
    fun stoppedProfileSetupBootstrapsOnlyWhenConfirmedMissingAndPreservesListenerRollback() = files {
        val stopped = ticket.copy(state = SessionState.STOPPED)
        val applied = CandidateOutcome("applied", "", "none")
        val setupRequest = SettingsRequest(stopped, "profileSetup", "{}", profileId = 12, profileOwner = owner)
        val first = candidate("A").copy(receipt = stopped, baseDigest = store().baseline())

        // Brand-new profile with no confirmed.json yet: profileSetup bootstraps it.
        val bootstrapped = first.promoteStopped(store(), setupRequest, applied)
        assertEquals(a.digest, bootstrapped.baseDigest)
        assertEquals(a, store().latest(12, owner))
        assertEquals(a.payload(init), store().prepare(QuickSetupPayload(init, "{}"), 12))
        // Subsequent in-app Start publishRuntime must still succeed with updated baseDigest.
        bootstrapped.publish(store(), "ticket", false, true, { true }, { true })
        bootstrapped.staged.delete()
        verifyA()

        // Existing confirmed A: profileSetup with unverified B must NOT overwrite confirmed A,
        // preserving permitsListenerRetry rollback if start hits PROXY_LISTENER_START_FAILED.
        val candidateB = candidate("B").copy(receipt = stopped, baseDigest = store().baseline())
        val unchanged = candidateB.promoteStopped(store(), setupRequest, applied)
        assertEquals(candidateB, unchanged)
        assertEquals(a.digest, unchanged.baseDigest)
        verifyA()
        assertTrue(
            permitsListenerRetry(
                unchanged,
                stopped,
                ServiceErrorCode.PROXY_LISTENER_START_FAILED,
                cleanupConfirmed = true,
                stillOwned = true,
                confirmed = store().latest(12, owner),
            ),
        )
        candidateB.staged.delete()
    }

    @Test
    fun stoppedProfileSyncPromotesNonDegradedEditsForColdStart() = files {
        installA()
        val stopped = ticket.copy(state = SessionState.STOPPED)
        val applied = CandidateOutcome("applied", "", "none")
        val syncRequest = SettingsRequest(stopped, "profileStoppedSync", "{}", profileId = 12, profileOwner = owner)

        // Degraded stopped sync must not replace existing complete confirmed A.
        val degradedB = candidate("B").copy(
            image = b.copy(degraded = true),
            receipt = stopped,
            baseDigest = store().baseline(),
        )
        val kept = degradedB.promoteStopped(store(), syncRequest, applied.copy(degraded = true))
        assertEquals(degradedB, kept)
        verifyA()
        degradedB.staged.delete()

        // Complete stopped sync promotes B to confirmed.json and compatibility config.yaml.
        val editB = candidate("B").copy(receipt = stopped, baseDigest = store().baseline())
        val promoted = editB.promoteStopped(store(), syncRequest, applied)
        assertEquals(b.digest, promoted.baseDigest)
        assertEquals("B", compatibility.readText())
        assertEquals(b, store().latest(12, owner))
        assertEquals(b.payload(init), store().prepare(QuickSetupPayload(init, "{}"), 12))
        // Subsequent in-app start can still publish using the updated baseDigest.
        promoted.publish(store(), "ticket", false, true, { true }, { true })
        promoted.staged.delete()
        assertEquals(b, store().latest(12, owner))

        // profileFallback and non-STOPPED states must never trigger stopped promotion.
        assertFalse(shouldPromoteStoppedCandidate(syncRequest.copy(operation = "profileFallback"), applied, false))
        assertFalse(shouldPromoteStoppedCandidate(syncRequest.copy(expected = ticket), applied, false))
        assertFalse(shouldPromoteStoppedCandidate(syncRequest, CandidateOutcome("parse", "bad", "none"), false))
    }

    @Test
    fun selectCleansDeletedProfileArchivesOnlyWhenAllFiveGuardsHold() = files {
        installA()
        val orphanDir = File(root, "19").apply { mkdirs() }
        val orphanYaml = File(orphanDir, "${"d".repeat(32)}.${"e".repeat(64)}.yaml").apply { writeText("secret") }
        val orphanIndex = File(orphanDir, "confirmed.json").apply { writeText("""{"owner":"${"d".repeat(32)}"}""") }
        val orphanGen = File(home, ".provider-generations/19").apply {
            parentFile!!.mkdirs()
            writeText("f".repeat(32))
        }
        val orphanOwner = File(home, ".runtime-owners/19")
        val sourcePending = File(home, ".source-pending-v1/19")
        val restoreMarker = File(home, ".restore-pending")

        // Guard 2: .runtime-owners/$key present (even empty/unparseable) blocks cleanup.
        orphanOwner.writeText("")
        store().select(12, owner, protectedIds = emptySet())
        assertTrue(orphanYaml.exists() && orphanIndex.exists() && orphanGen.exists())
        assertTrue(orphanOwner.delete())

        // Guard 3: .source-pending-v1/$key present blocks cleanup.
        sourcePending.parentFile!!.mkdirs()
        sourcePending.writeText("pending")
        store().select(12, owner, protectedIds = emptySet())
        assertTrue(orphanYaml.exists() && orphanIndex.exists() && orphanGen.exists())
        assertTrue(sourcePending.delete())

        // Guard 4: .restore-pending present blocks cleanup.
        restoreMarker.mkdir()
        store().select(12, owner, protectedIds = emptySet())
        assertTrue(orphanYaml.exists() && orphanIndex.exists() && orphanGen.exists())
        assertTrue(restoreMarker.delete())

        // Guard 5: active or pending profile ID blocks cleanup.
        store().select(12, owner, protectedIds = setOf(19L))
        assertTrue(orphanYaml.exists() && orphanIndex.exists() && orphanGen.exists())

        // Symlink safety: a symlink inside orphanDir must never delete its external target.
        val outside = File(home.parentFile, "outside-secret.txt").apply { writeText("keep") }
        val link = File(orphanDir, "link.yaml")
        Files.createSymbolicLink(link.toPath(), outside.toPath())
        store().select(12, owner, protectedIds = emptySet())
        assertTrue(outside.exists())
        assertFalse(orphanYaml.exists())
        assertFalse(orphanIndex.exists())
        assertFalse(orphanGen.exists())
        assertTrue(orphanDir.exists()) // non-empty because symlink was skipped
        assertTrue(Files.deleteIfExists(link.toPath()))

        // All 5 guards satisfied with no symlinks: orphan dir & provider generation removed; profile 12 intact.
        orphanYaml.writeText("secret2")
        orphanGen.writeText("f".repeat(32))
        store().select(12, owner, protectedIds = emptySet())
        assertFalse(orphanDir.exists())
        assertFalse(orphanGen.exists())
        assertTrue(File(home, ".provider-generations").isDirectory)
        verifyA()
    }
}
