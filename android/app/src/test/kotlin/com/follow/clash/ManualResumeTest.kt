package com.follow.clash

import com.follow.clash.service.models.SessionSnapshot
import com.follow.clash.service.models.SessionTransitions
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlinx.coroutines.runBlocking

class ManualResumeTest {
    private val paused = SessionTransitions.paused(SessionTransitions.starting(5, 100))

    @Test
    fun anotherPackagePreparedWhilePausedRequiresPreparationOnEveryRetry() = runBlocking {
        var state = paused
        var owner = "profile"
        var requests = 0
        var resumes = 0
        suspend fun tap() = resumeExistingSession(
            current = { true },
            snapshot = { state },
            prepare = {
                requests++
                if (requests > 1) owner = "main"
                owner == "main"
            },
            resume = {
                assertEquals("main", owner)
                assertEquals(paused, it)
                resumes++
                state = SessionTransitions.running(it)
                true
            },
        )
        assertEquals(ManualResumeResult.PERMISSION_REQUIRED, tap())
        assertEquals(0, resumes)
        assertEquals(paused, state)
        assertEquals(ManualResumeResult.RESUMED, tap())
        owner = "official"
        state = paused
        assertEquals(ManualResumeResult.RESUMED, tap())
        assertEquals(3, requests)
        assertEquals(2, resumes)
    }

    @Test
    fun delayedConsentCannotReviveStoppedOrReplacementSessions() = runBlocking {
        for (next in listOf(paused, SessionSnapshot.stopped(), paused.copy(sessionId = 6),
            paused.copy(startedAt = 101), SessionTransitions.stopping(paused))) {
            var state = paused
            var stopped = false
            val result = resumeExistingSession(
                current = { !stopped },
                snapshot = { state },
                prepare = {
                    state = next
                    stopped = next == paused // Stop requested, snapshot still unchanged.
                    true
                },
                resume = { error("stale command") },
            )
            assertEquals(ManualResumeResult.SESSION_CHANGED, result)
        }
    }

    @Test
    fun noPermissionRequestForStoppedOrRunningSession() = runBlocking {
        val running = SessionTransitions.running(paused)
        for (state in listOf(SessionSnapshot.stopped(), running)) {
            val result = resumeExistingSession(
                current = { true },
                snapshot = { state },
                prepare = { error("unexpected permission request") },
                resume = { assertEquals(running, it); true },
            )
            assertEquals(if (state == running) ManualResumeResult.RESUMED
                else ManualResumeResult.SESSION_CHANGED, result)
        }
    }

    @Test
    fun bothNativeConfirmationAndRunningReadbackAreRequired() = runBlocking {
        for (accepted in listOf(true, false)) {
            var state = paused
            val result = resumeExistingSession(
                current = { true },
                snapshot = { state },
                prepare = { true },
                resume = {
                    if (!accepted) state = SessionTransitions.running(it)
                    accepted
                },
            )
            assertEquals(ManualResumeResult.FAILED, result)
        }
        assertNull(ManualResumeResult.RESUMED.notice())
        for (outcome in ManualResumeResult.entries.filterNot { it == ManualResumeResult.RESUMED }) {
            assertNotNull(outcome.notice("zh"))
            assertNotNull(outcome.notice("en"))
        }
    }
}
