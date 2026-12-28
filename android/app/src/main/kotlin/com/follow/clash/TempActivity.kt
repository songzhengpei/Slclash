package com.follow.clash

import android.app.Activity
import android.os.Bundle
import com.follow.clash.common.GlobalState
import com.follow.clash.common.Phase4Mark
import com.follow.clash.common.QuickAction
import com.follow.clash.common.action
import com.follow.clash.service.VpnController
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

class TempActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Phase4Mark.emit(
            "vpn_quick_action",
            mapOf(
                "action" to intent.action?.substringAfterLast('.'),
                "run_state" to VpnController.runStateFlow.value,
                "session_state" to VpnController.sessionSnapshot.state,
            ),
        )
        when (intent.action) {
            QuickAction.START.action -> {
                val epoch = VpnController.stopEpoch.get()
                awaitFinish { SessionCommandHandler.handleStartServiceAction(epoch) }
            }

            QuickAction.STOP.action -> {
                intent.dataString?.let { target ->
                    GlobalState.launch(start = CoroutineStart.UNDISPATCHED) {
                        SessionCommandHandler.handleStopServiceAction(notificationTarget = target)
                    }
                }
                finishSafely()
            }

            QuickAction.TOGGLE.action -> {
                awaitFinish { SessionCommandHandler.handleToggleAction() }
            }

            QuickAction.SMART_STOP.action -> {
                GlobalState.launch {
                    SessionCommandHandler.handleSmartStopAction()
                }
                finishSafely()
            }

            QuickAction.SMART_RESUME.action -> {
                awaitFinish { SessionCommandHandler.handleSmartResumeAction() }
            }

            else -> finishSafely()
        }
    }

    private fun awaitFinish(block: suspend () -> Unit) {
        GlobalState.launch {
            try {
                withTimeoutOrNull(8_000L) { block() }
            } finally {
                withContext(Dispatchers.Main) { finishSafely() }
            }
        }
    }

    private fun finishSafely() {
        if (!isFinishing && !isDestroyed) finish()
    }
}
