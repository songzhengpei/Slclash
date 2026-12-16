package com.follow.clash.service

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
}
