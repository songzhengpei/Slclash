package com.follow.clash.service

import com.follow.clash.service.models.SessionSnapshot
import com.follow.clash.service.models.SessionState
import com.follow.clash.service.models.SessionTransitions
import com.google.gson.Gson
import com.google.gson.JsonParser
import java.io.File
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFails
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

class SettingsFenceTest {
    private val gate = SettingsGate()
    private val running = SessionSnapshot(7L, SessionState.RUNNING, 42L)
    private fun fence(snapshot: SessionSnapshot = running) =
        requireNotNull(gate.read(snapshot, "remote-a", 1L))

    @Test
    fun sameIdPauseResumeAndNewIntentInvalidateEverySettingsOperation() {
        val token = fence()
        val paused = SessionTransitions.paused(running)
        gate.sessionChanged()
        val pauseFence = fence(paused)
        gate.sessionChanged()
        for (method in listOf("setupConfig", "updateConfig", "sync", "reconfigure")) {
            val request = SettingsRequest(token, method, "{}")
            assertFalse(gate.permits(request, pauseFence, false))
            assertFalse(gate.permits(request.copy(expected = pauseFence), pauseFence, false))
            assertFalse(gate.permits(request, fence(), false))
            val next = request.copy(expected = fence())
            assertTrue(gate.permits(next, fence(), false))
            assertFalse(gate.permits(next, fence(), true))
            assertFalse(gate.permits(next, gate.read(running, "remote-a", 2L), false))
            assertFalse(gate.permits(next, gate.read(running, "remote-b", 1L), false))
            assertFalse(gate.permits(next, fence(running.copy(sessionId = 8L)), false))
        }
    }

    @Test
    fun startupCanPrepareProfileButCannotApplyRunningSettings() {
        val stopped = fence(SessionSnapshot.stopped())
        val request = SettingsRequest(stopped, "profileSetup", "{}")
        assertTrue(gate.permits(request, stopped, true))
        assertFalse(gate.permits(request.copy(operation = "setupConfig"), stopped, true))
        assertFalse(gate.permits(request, null, false))
        val starting = fence(running.copy(state = SessionState.STARTING))
        assertFalse(gate.permits(request.copy(expected = starting), starting, false))
    }

    @Test
    fun inFlightMutationBlocksConfirmationAndLateCompletionCannotReleaseAnother() {
        val token = fence()
        val request = SettingsRequest(token, "updateConfig", "{}")
        val first = gate.begin()
        assertNull(gate.read(running, "remote-a", 1L))
        assertFalse(gate.permits(request, token, false))
        assertFails { gate.begin() }
        assertTrue(gate.finish(first))
        assertNotEquals(token.configRevision, fence().configRevision)
        assertFalse(gate.permits(request, fence(), false))
        val second = gate.begin()
        assertFalse(gate.finish(first))
        assertTrue(gate.busy)
        gate.sessionChanged()
        assertTrue(gate.finish(second))
        assertNotEquals(token.copy(configRevision = second), fence())
    }

    @Test
    fun onlyAnExplicitCoreReplyWithMatchingIdentityIsConfirmed() {
        val ok = """{"id":"v1","method":"setupConfig","code":0,"data":""}"""
        assertEquals("", settingsCoreMessage(ok, "v1", "setupConfig"))
        assertNull(settingsCoreMessage(ok, "v2", "setupConfig"))
        assertNull(settingsCoreMessage(ok, "v1", "updateConfig"))
        assertNull(settingsCoreMessage(ok.replace(":0", ":-1"), "v1", "setupConfig"))
        assertNull(settingsCoreMessage(null, "v1", "setupConfig"))
        assertNull(settingsCoreMessage("{}", "v1", "setupConfig"))
        for (method in listOf("initClash", "setupConfig", "updateConfig", "shutdown")) {
            assertTrue(isCoreConfigMutation(settingsCoreCommand(method, "{}", "id")))
        }
        assertFalse(isCoreConfigMutation(settingsCoreCommand("getProxies", "setupConfig", "id")))
    }

    @Test
    fun binderJsonUsesTheSameWireKeysAsDart() {
        val json = Gson()
        val token = fence()
        val input = json.toJson(SettingsRequest(token, "setupConfig", "{}", "name", "hash", "old"))
        val decoded = JsonParser.parseString(input).asJsonObject
        assertEquals(
            setOf("expected", "operation", "data", "stagedName", "expectedSha256", "currentSha256"),
            decoded.keySet(),
        )
        val fields = setOf("sessionId", "state", "epoch", "configRevision")
        assertEquals(fields, decoded.getAsJsonObject("expected").keySet())
        val response = JsonParser.parseString(json.toJson(SettingsReceipt(token, ""))).asJsonObject
        assertEquals(setOf("fence", "message", "degraded"), response.keySet())
        assertEquals(fields, response.getAsJsonObject("fence").keySet())
        assertTrue(response.getAsJsonPrimitive("degraded").isBoolean)
        assertFalse(response.get("degraded").asBoolean)
        val applied = SettingsReceipt(token, "", "applied", "none", degraded = true)
        val degraded = JsonParser.parseString(json.toJson(applied)).asJsonObject
        assertEquals(setOf("fence", "message", "stage", "rollback", "degraded"), degraded.keySet())
        assertTrue(degraded.getAsJsonPrimitive("degraded").isBoolean)
        assertTrue(degraded.get("degraded").asBoolean)
        assertEquals("applied", degraded.get("stage").asString)
        assertEquals("none", degraded.get("rollback").asString)
    }

    @Test
    fun stageRequiresAnExactNameDigestAndExpectedCurrentContents() {
        val dir = Files.createTempDirectory("settings-fence").toFile().canonicalFile
        val name = ".settings-${"a".repeat(32)}.yaml"
        val file = File(dir, name)
        val digest = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        val request = SettingsRequest(fence(), "setupConfig", "{}", name, digest)
        try {
            file.writeText("abc")
            assertEquals(file, verifiedSettingsCandidate(dir, request))
            assertFails { verifiedSettingsCandidate(dir, request.copy(stagedName = "../$name")) }
            assertFails { verifiedSettingsCandidate(dir, request.copy(stagedName = "config.yaml")) }
            file.writeText("changed")
            assertFails { verifiedSettingsCandidate(dir, request) }
            assertFails { verifySettingsDigest(file, digest) }
            val gson = Gson()
            assertEquals(request, gson.fromJson(gson.toJson(request), SettingsRequest::class.java))
        } finally {
            file.delete()
            dir.delete()
        }
    }
}
