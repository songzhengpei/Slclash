package com.follow.clash

import android.app.Activity
import android.os.Bundle
import com.follow.clash.common.QuickAction
import com.follow.clash.common.Phase4Mark
import com.follow.clash.common.action
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

class TempActivity : Activity(),
    CoroutineScope by CoroutineScope(SupervisorJob() + Dispatchers.Default) {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Phase4Mark.emit(
            "vpn_quick_action",
            mapOf(
                "action" to intent.action?.substringAfterLast('.'),
                "run_state" to State.runStateFlow.value,
                "session_state" to State.sessionSnapshot.state,
            ),
        )
        when (intent.action) {
            QuickAction.START.action -> {
                val epoch = State.currentStopEpoch
                launch {
                    State.handleStartServiceAction(epoch)
                }
            }

            QuickAction.STOP.action -> {
                // Only notification Stop uses this action. Never reinterpret
                // a legacy or malformed notification as a global Stop.
                intent.dataString?.let { target ->
                    launch(start = CoroutineStart.UNDISPATCHED) {
                        State.handleStopServiceAction(notificationTarget = target)
                    }
                }
            }

            QuickAction.TOGGLE.action -> {
                launch {
                    State.handleToggleAction()
                }
            }

            QuickAction.SMART_STOP.action -> {
                launch {
                    State.handleSmartStopAction()
                }
            }

            QuickAction.SMART_RESUME.action -> {
                launch {
                    State.handleSmartResumeAction()
                }
            }
        }
        finish()
    }
}
