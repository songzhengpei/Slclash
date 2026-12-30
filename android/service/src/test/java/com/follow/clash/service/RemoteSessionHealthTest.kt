package com.follow.clash.service

import android.content.ComponentCallbacks2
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
    fun taskRemovalRespectsExcludeFromRecentsAndKeepVpnSetting() {
        assertTrue(shouldStopOnTaskRemoved(excludeFromRecents = false, keepVpnOnTaskRemoved = false))
        assertFalse(shouldStopOnTaskRemoved(excludeFromRecents = true, keepVpnOnTaskRemoved = false))
        assertFalse(shouldStopOnTaskRemoved(excludeFromRecents = false, keepVpnOnTaskRemoved = true))
        assertFalse(shouldStopOnTaskRemoved(excludeFromRecents = true, keepVpnOnTaskRemoved = true))
    }

    @Test
    fun parseFlutterAppSettingBooleanExtractsBooleanSafely() {
        assertEquals(true, parseFlutterAppSettingBoolean("""{"appSettingProps":{"hidden":true}}""", "hidden"))
        assertEquals(false, parseFlutterAppSettingBoolean("""{"appSettingProps":{"hidden":false}}""", "hidden"))
        assertEquals(
            true,
            parseFlutterAppSettingBoolean("""{"appSettingProps":{"keepVpnOnTaskRemoved":true}}""", "keepVpnOnTaskRemoved"),
        )
        assertEquals(
            false,
            parseFlutterAppSettingBoolean("""{"appSettingProps":{"keepVpnOnTaskRemoved":false}}""", "keepVpnOnTaskRemoved"),
        )
        assertNull(parseFlutterAppSettingBoolean("""{"currentProfileId":1}""", "hidden"))
        assertNull(parseFlutterAppSettingBoolean("""{"appSettingProps":{}}""", "keepVpnOnTaskRemoved"))
        assertNull(parseFlutterAppSettingBoolean("""{"appSettingProps":{"hidden":"true"}}""", "hidden"))
        assertNull(parseFlutterAppSettingBoolean("{not-json", "keepVpnOnTaskRemoved"))
        assertNull(parseFlutterAppSettingBoolean(null, "hidden"))
        assertNull(parseFlutterAppSettingBoolean("", "keepVpnOnTaskRemoved"))
        assertNull(parseFlutterAppSettingBoolean("   ", "hidden"))
    }

    @Test
    fun decideStartCommandCoversExplicitAndStickyRestartBranches() {
        assertEquals(
            StartCommandDecision.STOP_SELF,
            decideStartCommand(
                hasIntent = true,
                operational = false,
                sessionState = SessionState.STOPPED,
                desiredSessionActive = true,
                hasStickyHandler = true,
            ),
        )
        assertEquals(
            StartCommandDecision.KEEP_RUNNING,
            decideStartCommand(
                hasIntent = true,
                operational = false,
                sessionState = SessionState.STARTING,
                desiredSessionActive = false,
                hasStickyHandler = false,
            ),
        )
        assertEquals(
            StartCommandDecision.KEEP_RUNNING,
            decideStartCommand(
                hasIntent = true,
                operational = true,
                sessionState = SessionState.RUNNING,
                desiredSessionActive = true,
                hasStickyHandler = true,
            ),
        )
        assertEquals(
            StartCommandDecision.KEEP_RUNNING,
            decideStartCommand(
                hasIntent = true,
                operational = false,
                sessionState = SessionState.PAUSED,
                desiredSessionActive = true,
                hasStickyHandler = true,
            ),
        )
        assertEquals(
            StartCommandDecision.KEEP_RUNNING,
            decideStartCommand(
                hasIntent = true,
                operational = true,
                sessionState = SessionState.STOPPED,
                desiredSessionActive = false,
                hasStickyHandler = true,
            ),
        )
        // Default user (keep=false, hidden=false) LMK kill while desired_session_state == RUNNING
        assertTrue(shouldStopOnTaskRemoved(excludeFromRecents = false, keepVpnOnTaskRemoved = false))
        assertEquals(
            StartCommandDecision.STICKY_RESTART,
            decideStartCommand(
                hasIntent = false,
                operational = false,
                sessionState = SessionState.STOPPED,
                desiredSessionActive = true,
                hasStickyHandler = true,
            ),
        )
        // keep=true LMK kill while desired_session_state == RUNNING
        assertFalse(shouldStopOnTaskRemoved(excludeFromRecents = false, keepVpnOnTaskRemoved = true))
        assertEquals(
            StartCommandDecision.STICKY_RESTART,
            decideStartCommand(
                hasIntent = false,
                operational = false,
                sessionState = SessionState.STOPPED,
                desiredSessionActive = true,
                hasStickyHandler = true,
            ),
        )
        // Explicit stop / onRevoke / default-policy swipe writes desired_session_state == STOPPED
        assertEquals(
            StartCommandDecision.STOP_SELF,
            decideStartCommand(
                hasIntent = false,
                operational = false,
                sessionState = SessionState.STOPPED,
                desiredSessionActive = false,
                hasStickyHandler = true,
            ),
        )
        assertEquals(
            StartCommandDecision.STOP_SELF,
            decideStartCommand(
                hasIntent = false,
                operational = false,
                sessionState = SessionState.STOPPED,
                desiredSessionActive = true,
                hasStickyHandler = false,
            ),
        )
        assertEquals(
            StartCommandDecision.KEEP_RUNNING,
            decideStartCommand(
                hasIntent = false,
                operational = false,
                sessionState = SessionState.STARTING,
                desiredSessionActive = true,
                hasStickyHandler = false,
            ),
        )
    }

    @Suppress("DEPRECATION")
    @Test
    fun coreMemoryTrimmerFiltersMemoryLevels() {
        assertTrue(CoreMemoryTrimmer.shouldTrim(ComponentCallbacks2.TRIM_MEMORY_BACKGROUND))
        assertTrue(CoreMemoryTrimmer.shouldTrim(ComponentCallbacks2.TRIM_MEMORY_MODERATE))
        assertTrue(CoreMemoryTrimmer.shouldTrim(ComponentCallbacks2.TRIM_MEMORY_COMPLETE))
        assertTrue(CoreMemoryTrimmer.shouldTrim(ComponentCallbacks2.TRIM_MEMORY_RUNNING_CRITICAL))
        assertFalse(CoreMemoryTrimmer.shouldTrim(ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN))
        assertFalse(CoreMemoryTrimmer.shouldTrim(ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW))
        assertFalse(CoreMemoryTrimmer.shouldTrim(ComponentCallbacks2.TRIM_MEMORY_RUNNING_MODERATE))
    }
}
