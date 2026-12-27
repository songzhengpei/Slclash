package com.follow.clash

import com.follow.clash.service.RunState
import com.follow.clash.service.models.ServiceErrorCode
import com.follow.clash.service.models.ServiceOperationResult
import com.follow.clash.service.models.SessionState
import com.follow.clash.service.models.SessionSnapshot
import com.follow.clash.service.models.notificationStopData
import com.follow.clash.service.runStateForSessionState
import kotlin.test.Test
import kotlin.test.assertEquals

class RunStateMappingTest {
    @Test
    fun listenerNoticeIsConditionalAndNeverDisclosesTheNativeMessage() {
        val failure = ServiceOperationResult.failure(
            ServiceErrorCode.PROXY_LISTENER_START_FAILED, "bind /private/path:12345",
        )
        for (message in listOf(failure.message, null, "")) {
            val result = failure.copy(message = message)
            assertEquals(
                "代理监听尚未就绪。若无法连接，请检查代理端口是否被占用。",
                startFailureNotice(result, true, "zh"),
            )
            assertEquals(
                "Proxy listener not ready. If you can’t connect, check if the port is in use.",
                startFailureNotice(result, true, "en"),
            )
        }
        assertEquals(null, startFailureNotice(failure, false))
        assertEquals(null, startFailureNotice(failure.copy(success = true), true))
    }

    @Test
    fun unrelatedFailuresKeepTheirExistingNoticeWithoutInferringAPortConflict() {
        val failure = ServiceOperationResult.failure(ServiceErrorCode.VPN_REVOKED)
        assertEquals(null, startFailureNotice(failure, true))
        assertEquals(null, startFailureNotice(failure.copy(message = ""), true))
        assertEquals("VPN revoked", startFailureNotice(failure.copy(message = "VPN revoked"), true))
    }

    @Test
    fun delayedNotificationDoesNotTargetReplacementWithColdOrStaleAppCache() {
        val a = SessionSnapshot(7L, SessionState.RUNNING, 420L)
        val target = requireNotNull(a.notificationStopData())
        val cold = SessionSnapshot.stopped()
        for (b in listOf(a.copy(sessionId = 8L), a.copy(startedAt = 421L), cold)) {
            assertEquals(false, target == b.notificationStopData())
            for (cached in listOf(cold, a, b)) {
                assertEquals(StopRequestAction.WAIT_FOR_TRANSITION, stopRequestAction(cached, b, target))
            }
        }
        val paused = a.copy(state = SessionState.PAUSED)
        assertEquals(target, paused.notificationStopData())
        assertEquals(StopRequestAction.FULL_STOP, stopRequestAction(cold, paused, target))
        assertEquals(StopRequestAction.FULL_STOP, stopRequestAction(cold, a, target))
    }

    @Test
    fun immediateSmartPauseStillAcknowledgesStart() {
        assertEquals(true, startAcknowledged(SessionState.RUNNING))
        assertEquals(true, startAcknowledged(SessionState.PAUSED))
        assertEquals(false, startAcknowledged(SessionState.STARTING))
        assertEquals(false, startAcknowledged(SessionState.STOPPED))
    }

    @Test
    fun permissionCompletionDependsOnIntentNotObservedRunState() {
        // A STOPPED snapshot during the dialog does not cancel permission work.
        assertEquals(true, permissionIntentIsCurrent(7L, 7L, 7L))
        // An explicit Stop invalidates the same completion, even if UI is PENDING.
        assertEquals(false, permissionIntentIsCurrent(7L, 7L, 8L))
        assertEquals(false, permissionIntentIsCurrent(7L, null, 7L))
        assertEquals(false, permissionIntentIsCurrent(7L, 8L, 8L))
    }

    @Test
    fun sessionStatesKeepExistingRunStateMapping() {
        assertEquals(RunState.START, runStateForSessionState(SessionState.RUNNING))
        assertEquals(RunState.PENDING, runStateForSessionState(SessionState.STARTING))
        assertEquals(RunState.PENDING, runStateForSessionState(SessionState.STOPPING))
        assertEquals(RunState.STOP, runStateForSessionState(SessionState.PAUSED))
        assertEquals(RunState.STOP, runStateForSessionState(SessionState.STOPPED))
        assertEquals(RunState.STOP, runStateForSessionState("UNKNOWN"))
    }

    @Test
    fun toggleUsesAuthoritativeSessionState() {
        assertEquals(SessionCommand.STOP, toggleCommandForSessionState(SessionState.RUNNING))
        assertEquals(SessionCommand.SMART_RESUME, toggleCommandForSessionState(SessionState.PAUSED))
        assertEquals(SessionCommand.START, toggleCommandForSessionState(SessionState.STOPPED))
        assertEquals(SessionCommand.NONE, toggleCommandForSessionState(SessionState.STARTING))
        assertEquals(SessionCommand.NONE, toggleCommandForSessionState(SessionState.STOPPING))
    }

    @Test
    fun explicitStopCanCancelRecoveryAndRetryOnlyFailedCleanupForCurrentSession() {
        val starting = SessionSnapshot(7, SessionState.STARTING)
        val stopping = starting.copy(state = SessionState.STOPPING)
        val failed = stopping.copy(lastErrorCode = "timeout")
        assertEquals(StopRequestAction.FULL_STOP, stopRequestAction(SessionSnapshot.stopped(), starting))
        assertEquals(StopRequestAction.WAIT_FOR_TRANSITION, stopRequestAction(starting, stopping))
        assertEquals(StopRequestAction.FULL_STOP, stopRequestAction(starting, failed))
        assertEquals(StopRequestAction.WAIT_FOR_TRANSITION, stopRequestAction(failed, starting.copy(sessionId = 8)))
    }

    @Test
    fun stopRequestCancelsPreparationAndWaitingRecoveryButDoesNotDuplicateStop() {
        assertEquals(
            StopRequestAction.CANCEL_AND_CHECK_RECOVERY,
            stopRequestActionForSessionState(SessionState.STOPPED),
        )
        assertEquals(
            StopRequestAction.FULL_STOP,
            stopRequestActionForSessionState(SessionState.STARTING),
        )
        assertEquals(
            StopRequestAction.WAIT_FOR_TRANSITION,
            stopRequestActionForSessionState(SessionState.STOPPING),
        )
        assertEquals(
            StopRequestAction.FULL_STOP,
            stopRequestActionForSessionState(SessionState.RUNNING),
        )
        assertEquals(
            StopRequestAction.FULL_STOP,
            stopRequestActionForSessionState(SessionState.PAUSED),
        )
    }

    @Test
    fun explicitStartRevalidatesCachedRunningState() {
        assertEquals(true, canAttemptExplicitStart(RunState.STOP))
        assertEquals(true, canAttemptExplicitStart(RunState.START))
        assertEquals(false, canAttemptExplicitStart(RunState.PENDING))
    }

    @Test
    fun pendingExplicitStartUsesAuthoritativeReconciliation() {
        assertEquals(
            true,
            canAttemptExplicitStartAfterReconcile(RunState.PENDING, SessionState.STOPPED),
        )
        assertEquals(
            true,
            canAttemptExplicitStartAfterReconcile(RunState.PENDING, SessionState.RUNNING),
        )
        assertEquals(
            true,
            canAttemptExplicitStartAfterReconcile(RunState.PENDING, SessionState.PAUSED),
        )
        assertEquals(
            false,
            canAttemptExplicitStartAfterReconcile(RunState.PENDING, SessionState.STARTING),
        )
        assertEquals(
            false,
            canAttemptExplicitStartAfterReconcile(RunState.PENDING, SessionState.STOPPING),
        )
        assertEquals(
            false,
            canAttemptExplicitStartAfterReconcile(RunState.PENDING, null),
        )
    }

    @Test
    fun normalExplicitStartProjectionBehaviorIsUnchanged() {
        assertEquals(
            true,
            canAttemptExplicitStartAfterReconcile(RunState.START, null),
        )
        assertEquals(
            true,
            canAttemptExplicitStartAfterReconcile(RunState.STOP, null),
        )
    }

    @Test
    fun lifecycleSignalsWaitForATerminalSnapshot() {
        assertEquals(false, isTerminalSessionState(SessionState.STARTING))
        assertEquals(false, isTerminalSessionState(SessionState.STOPPING))
        assertEquals(true, isTerminalSessionState(SessionState.RUNNING))
        assertEquals(true, isTerminalSessionState(SessionState.PAUSED))
        assertEquals(true, isTerminalSessionState(SessionState.STOPPED))
    }
}
