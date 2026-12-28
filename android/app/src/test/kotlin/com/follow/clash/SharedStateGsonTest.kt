package com.follow.clash

import com.follow.clash.common.AccessControlMode
import com.follow.clash.models.SharedState
import com.google.gson.Gson
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull

class SharedStateGsonTest {
    @Test
    fun gsonParsesDartEncodedSharedStatePayload() {
        val dartPayload = """
            {
              "setupParams": {
                "selected-map": {},
                "test-url": "https://www.gstatic.com/generate_204"
              },
              "vpnOptions": {
                "enable": true,
                "port": 7890,
                "ipv6": false,
                "dnsHijacking": false,
                "accessControlProps": {
                  "enable": false,
                  "mode": "rejectSelected",
                  "acceptList": [],
                  "rejectList": [],
                  "sort": "none",
                  "isFilterSystemApp": true,
                  "isFilterNonInternetApp": true
                },
                "allowBypass": true,
                "systemProxy": true,
                "bypassDomain": ["localhost"],
                "stack": "gvisor",
                "routeAddress": []
              },
              "stopTip": "Stopping VPN",
              "startTip": "Starting VPN",
              "currentProfileName": "CI Smoke",
              "stopText": "Stop",
              "onlyStatisticsProxy": false
            }
        """.trimIndent()

        val parsed = Gson().fromJson(dartPayload, SharedState::class.java)
        assertNotNull(parsed)
        assertEquals("CI Smoke", parsed.currentProfileName)
        assertEquals("Stop", parsed.stopText)
        assertEquals(true, parsed.vpnOptions?.enable)
        assertEquals(7890, parsed.vpnOptions?.port)
        assertEquals(AccessControlMode.REJECT_SELECTED, parsed.vpnOptions?.accessControlProps?.mode)
    }
}
