package com.follow.clash.service

import com.follow.clash.service.models.ServiceErrorCode
import com.follow.clash.service.models.ServiceOperationResult
import com.follow.clash.service.models.SessionState
import com.follow.clash.service.models.SessionTransitions
import kotlinx.coroutines.runBlocking
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class RemoteSessionHealthTest {
    @Test
    fun runningSnapshotRequiresOperationalService() {
        assertTrue(canReuseRunningSession(SessionState.RUNNING, operational = true))
        assertFalse(canReuseRunningSession(SessionState.RUNNING, operational = false))
        assertFalse(canReuseRunningSession(SessionState.STOPPED, operational = true))
    }

    @Test
    fun operationalRunningExplicitStartReusesExistingSession() {
        val running = SessionTransitions.running(SessionTransitions.starting(7L, 10L))

        assertTrue(canReuseRunningSession(running.state, operational = true))
        assertEquals(7L, running.sessionId)
        assertEquals(10L, running.startedAt)
    }

    @Test
    fun revokeOnlyStopsTheSessionThatLostOwnership() {
        val revoked = SessionTransitions.running(SessionTransitions.starting(7L, 10L))
        val replacement = SessionTransitions.running(SessionTransitions.starting(8L, 20L))

        assertTrue(shouldStopRevokedSession(7L, revoked))
        assertFalse(shouldStopRevokedSession(7L, replacement))
        assertFalse(shouldStopRevokedSession(0L, revoked))
    }

    @Test
    fun physicalServiceDisconnectIsTerminal() {
        val snapshot = disconnectedSessionSnapshot("Service destroyed")

        assertEquals(SessionState.STOPPED, snapshot.state)
        assertEquals(ServiceErrorCode.SERVICE_DISCONNECTED, snapshot.lastErrorCode)
        assertEquals("Service destroyed", snapshot.lastErrorMessage)
    }

    @Test
    fun physicalStopIsolatesExceptionsAsServiceDisconnected() = runBlocking {
        val ok = physicalStop { ServiceOperationResult.success() }
        val failed = physicalStop { error("physical cleanup error") }

        assertTrue(ok.success)
        assertFalse(failed.success)
        assertEquals(ServiceErrorCode.SERVICE_DISCONNECTED, failed.errorCode)
        assertEquals("physical cleanup error", failed.message)
    }

    @Test
    fun matchesStopRequestGuardsAgainstStaleSessionStop() {
        assertTrue(matchesStopRequest(expected = null, current = 0L))
        assertTrue(matchesStopRequest(expected = null, current = 7L))
        assertFalse(matchesStopRequest(expected = 0L, current = 0L))
        assertFalse(matchesStopRequest(expected = 7L, current = 8L))
        assertTrue(matchesStopRequest(expected = 7L, current = 7L))
    }

    @Test
    fun taskRemovalRespectsExcludeFromRecents() {
        assertTrue(shouldStopOnTaskRemoved(excludeFromRecents = false))
        assertFalse(shouldStopOnTaskRemoved(excludeFromRecents = true))
    }

    @Test
    fun parseFlutterHiddenSettingExtractsBooleanSafely() {
        assertEquals(true, parseFlutterHiddenSetting("""{"appSettingProps":{"hidden":true}}"""))
        assertEquals(false, parseFlutterHiddenSetting("""{"appSettingProps":{"hidden":false}}"""))
        assertNull(parseFlutterHiddenSetting("""{"currentProfileId":1}"""))
        assertNull(parseFlutterHiddenSetting("""{"appSettingProps":{}}"""))
        assertNull(parseFlutterHiddenSetting("""{"appSettingProps":{"hidden":"true"}}"""))
        assertNull(parseFlutterHiddenSetting("{not-json"))
        assertNull(parseFlutterHiddenSetting(null))
        assertNull(parseFlutterHiddenSetting(""))
        assertNull(parseFlutterHiddenSetting("   "))
    }
}
