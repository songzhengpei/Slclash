package com.follow.clash.service

import android.content.Intent
import android.os.Process
import com.follow.clash.common.GlobalState
import com.follow.clash.common.Phase4Mark
import com.follow.clash.common.ServiceDelegate
import com.follow.clash.common.SessionPresence
import com.follow.clash.service.models.NotificationParams
import com.follow.clash.service.models.VpnOptions
import com.follow.clash.service.models.SessionSnapshot
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.sync.Mutex

object State {
    var options: VpnOptions? = null
    var notificationParamsFlow: MutableStateFlow<NotificationParams?> = MutableStateFlow(
        NotificationParams()
    )

    val runLock = Mutex()
    @Volatile internal var recoveryClaim: RecoveryClaim? = null
    internal val cleanup = PhysicalCleanup(runLock)
    internal var delegateGeneration = 0L
    internal val settingsGate = SettingsGate()
    @Volatile internal var settingsInstance: String? = null
    internal val lifecycle = ServiceLifecycle(VpnRecoveryStore.access)
    @OptIn(kotlinx.coroutines.ExperimentalCoroutinesApi::class)
    private val presenceDispatcher = Dispatchers.IO.limitedParallelism(1)
    @Volatile
    var onVpnRevoked: ((SessionSnapshot) -> Unit)? = null
    @Volatile
    internal var onDelegateDisconnected: ((Long, String) -> Unit)? = null
    internal val notificationSession = MutableStateFlow(SessionSnapshot.stopped())
    @Volatile
    var snapshot: SessionSnapshot = notificationSession.value
        set(value) {
            val previous = field
            val recoveryOwned = recoveryClaim?.starting === previous
            if (recoveryClaim?.starting !== value) recoveryClaim = null
            if (previous.state != value.state || previous.sessionId != value.sessionId) {
                settingsGate.sessionChanged()
            }
            field = value
            notificationSession.value = value
            Phase4Mark.emit(
                "vpn_state_transition",
                mapOf(
                    "layer" to "remote_session",
                    "recovery_owner" to recoveryOwned,
                    "old_state" to previous.state,
                    "new_state" to value.state,
                    "session_id" to value.sessionId,
                    "started_at" to value.startedAt,
                    "smart_paused" to value.smartPaused,
                    "error_code" to value.lastErrorCode,
                ),
            )
            val app = runCatching { GlobalState.application }.getOrNull() ?: return
            // The same-UID presence file is advisory. Keep the Binder snapshot
            // synchronous, but never put disk I/O ahead of physical shutdown.
            GlobalState.launch(presenceDispatcher) {
                if (snapshot !== value) return@launch
                runCatching {
                    SessionPresence.sync(
                        context = app,
                        pid = Process.myPid(),
                        state = value.state,
                        sessionId = value.sessionId,
                        startedAt = value.startedAt,
                        smartPaused = value.smartPaused,
                    )
                }
            }
        }

    @Volatile var delegate: ServiceDelegate<IBaseService>? = null

    var intent: Intent? = null
}
