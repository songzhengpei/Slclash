package com.follow.clash

import android.app.Activity
import android.os.Bundle
import com.follow.clash.common.GlobalState
import com.follow.clash.common.Phase4Mark
import com.follow.clash.common.QuickAction
import com.follow.clash.common.action
import com.follow.clash.service.VpnController
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.launch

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
                GlobalState.launch {
                    SessionCommandHandler.handleStartServiceAction(epoch)
                }
            }

            QuickAction.STOP.action -> {
                intent.dataString?.let { target ->
                    GlobalState.launch(start = CoroutineStart.UNDISPATCHED) {
                        SessionCommandHandler.handleStopServiceAction(notificationTarget = target)
                    }
                }
            }

            QuickAction.TOGGLE.action -> {
                GlobalState.launch {
                    SessionCommandHandler.handleToggleAction()
                }
            }

            QuickAction.SMART_STOP.action -> {
                GlobalState.launch {
                    SessionCommandHandler.handleSmartStopAction()
                }
            }

            QuickAction.SMART_RESUME.action -> {
                GlobalState.launch {
                    SessionCommandHandler.handleSmartResumeAction()
                }
            }
        }
        finish()
    }
}
