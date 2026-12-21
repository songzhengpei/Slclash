package com.follow.clash

import com.follow.clash.plugins.withPermissionStatus
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class VpnPermissionReceiptTest {
    @Test fun deniedPreparationDoesNotBecomeAnEstablishmentReceipt() {
        val stopped = """{"fence":{"state":"STOPPED"}}"""
        assertEquals(
            """{"fence":{"state":"STOPPED"},"vpnPermissionMissing":true}""",
            withPermissionStatus(stopped, true),
        )
        assertEquals(stopped, withPermissionStatus(stopped, false))
        for (state in listOf("PAUSED", "RUNNING", "STOPPING", "STARTING")) {
            val other = stopped.replace("STOPPED", state)
            assertEquals(other, withPermissionStatus(other, true))
        }
        assertNull(withPermissionStatus(null, true))
        assertNull(withPermissionStatus("secret", true))
    }
}
