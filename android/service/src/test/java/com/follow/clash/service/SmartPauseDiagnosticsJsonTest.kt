package com.follow.clash.service

import com.follow.clash.service.modules.PhysicalNetworkSnapshot
import com.google.gson.JsonParser
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class SmartPauseDiagnosticsJsonTest {
    @Test fun emptySnapshotPreservesNullNetwork() {
        val json = SmartPauseDiagnostics.toJson(SmartPauseConfig(), false, null)
        val root = JsonParser.parseString(json).asJsonObject
        assertTrue(root["latestNetwork"].isJsonNull)
        assertEquals(0, root.getAsJsonArray("entries").size())
        assertEquals(false, root["manualOverride"].asBoolean)
    }

    @Test fun fullSnapshotContainsOnlyDiagnosticFieldsInCaptureOrder() {
        val ring = BoundedRingBuffer<SmartPauseDiagnosticEntry>(100)
        for (time in 0L..100L) {
            ring.add(SmartPauseDiagnosticEntry(
                time, 0, 42, 9, "refresh", "RUNNING", null, SmartPauseDesiredState.PAUSED,
                SmartPausePhysicalNetwork.TRUSTED_WIFI, "wifi", 17, true, 5, true, null,
                SmartPauseAction.PAUSE,
            ))
        }
        val config = SmartPauseConfig(true, listOf("10.0.0.1"), false, listOf("app"))
        val network = PhysicalNetworkSnapshot(5, 17, "wifi", config.trustedNetworks, listOf("private"))
        val json = SmartPauseDiagnostics.toJson(config, true, network, ring.snapshot())
        val root = JsonParser.parseString(json).asJsonObject
        assertTrue(root["manualOverride"].asBoolean)
        assertEquals(JsonParser.parseString("""{
            "enabled":true,"closeConnections":false,"trustedNetworks":["10.0.0.1"],
            "triggerApplications":["app"]
        }"""), root["config"])
        assertEquals(JsonParser.parseString("""{
            "generation":5,"networkId":17,"transport":"wifi","ipv4Addresses":["10.0.0.1"],
            "isKnown":true,"reason":"EXPLICIT_REFRESH"
        }"""), root["latestNetwork"])
        val entries = root.getAsJsonArray("entries")
        assertEquals(100, entries.size())
        assertEquals(100L, entries[99].asJsonObject["timestamp"].asLong)
        assertEquals(JsonParser.parseString("""{
            "timestamp":1,"sessionId":9,"reason":"refresh","runtimeState":"RUNNING",
            "previousDesiredState":null,"desiredState":"PAUSED","networkState":"TRUSTED_WIFI",
            "networkTransport":"wifi","networkId":17,"trusted":true,"networkGeneration":5,
            "screenInteractive":true,"deviceIdle":null,"action":"PAUSE"
        }"""), entries[0])
    }
}
