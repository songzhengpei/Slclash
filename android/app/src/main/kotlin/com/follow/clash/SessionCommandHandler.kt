package com.follow.clash

import android.content.Context
import android.net.VpnService
import com.follow.clash.common.BetaDiagnostics
import com.follow.clash.common.GlobalState
import com.follow.clash.common.Phase4Mark
import com.follow.clash.models.SharedState
import com.follow.clash.plugins.AppPlugin
import com.follow.clash.plugins.TilePlugin
import com.follow.clash.service.RunState
import com.follow.clash.service.SettingsCoordinator
import com.follow.clash.service.VpnController
import com.follow.clash.service.models.NotificationParams
import com.follow.clash.service.models.ServiceErrorCode
import com.follow.clash.service.models.ServiceOperationResult
import com.follow.clash.service.models.SessionSnapshot
import com.follow.clash.service.models.SessionState
import com.follow.clash.service.models.notificationStopData
import com.follow.clash.service.runStateForSessionState
import com.google.gson.Gson
import com.google.gson.JsonParser
import io.flutter.embedding.engine.FlutterEngine
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.util.Locale

internal enum class SessionCommand {
    START, STOP, SMART_RESUME, NONE,
}

internal fun toggleCommandForSessionState(state: String): SessionCommand = when (state) {
    SessionState.RUNNING -> SessionCommand.STOP
    SessionState.PAUSED -> SessionCommand.SMART_RESUME
    SessionState.STOPPED -> SessionCommand.START
    else -> SessionCommand.NONE
}

internal fun startAcknowledged(state: String): Boolean =
    state == SessionState.RUNNING || state == SessionState.PAUSED

internal fun permissionIntentIsCurrent(expected: Long, pending: Long?, stopEpoch: Long): Boolean =
    expected == stopEpoch && pending == expected

internal fun startFailureNotice(
    result: ServiceOperationResult,
    current: Boolean,
    language: String = Locale.getDefault().language,
): String? {
    if (result.errorCode != ServiceErrorCode.PROXY_LISTENER_START_FAILED) {
        return result.message?.takeIf { it.isNotEmpty() }
    }
    if (result.success || !current) return null
    return if (language == "zh") {
        "代理监听尚未就绪。若无法连接，请检查代理端口是否被占用。"
    } else {
        "Proxy listener not ready. If you can’t connect, check if the port is in use."
    }
}

internal enum class StopRequestAction {
    CANCEL_AND_CHECK_RECOVERY,
    FULL_STOP,
    WAIT_FOR_TRANSITION,
}

internal fun stopRequestActionForSessionState(
    state: String,
    errorCode: String? = null,
): StopRequestAction = when (state) {
    SessionState.RUNNING, SessionState.PAUSED, SessionState.STARTING -> StopRequestAction.FULL_STOP
    SessionState.STOPPING -> if (errorCode != null) StopRequestAction.FULL_STOP else StopRequestAction.WAIT_FOR_TRANSITION
    SessionState.STOPPED -> StopRequestAction.CANCEL_AND_CHECK_RECOVERY
    else -> StopRequestAction.WAIT_FOR_TRANSITION
}

internal fun stopRequestAction(
    cached: SessionSnapshot,
    fresh: SessionSnapshot,
    notificationTarget: String? = null,
): StopRequestAction {
    if (notificationTarget != null) {
        if (notificationTarget != fresh.notificationStopData()) return StopRequestAction.WAIT_FOR_TRANSITION
        return stopRequestActionForSessionState(fresh.state, fresh.lastErrorCode)
    }
    if (fresh.state != SessionState.STOPPED && cached.sessionId != 0L && cached.sessionId != fresh.sessionId) {
        return StopRequestAction.WAIT_FOR_TRANSITION
    }
    return stopRequestActionForSessionState(fresh.state, fresh.lastErrorCode)
}

internal fun canAttemptExplicitStart(runState: RunState): Boolean = runState != RunState.PENDING

internal fun canAttemptExplicitStartAfterReconcile(
    localState: RunState,
    authoritativeState: String?,
): Boolean {
    if (localState != RunState.PENDING) return canAttemptExplicitStart(localState)
    val reconciledState = authoritativeState?.let(::runStateForSessionState) ?: return false
    return canAttemptExplicitStart(reconciledState)
}

internal fun isTerminalSessionState(state: String): Boolean =
    state != SessionState.STARTING && state != SessionState.STOPPING

/** In-process coordinator bridging Flutter plugins/Tile/TempActivity to [VpnController]. */
object SessionCommandHandler {
    private val commandLock = Mutex()
    private var pendingStartEpoch: Long? = null

    @Volatile var flutterEngine: FlutterEngine? = null

    val appPlugin: AppPlugin? get() = flutterEngine?.plugin<AppPlugin>()
    val tilePlugin: TilePlugin? get() = flutterEngine?.plugin<TilePlugin>()

    @get:Synchronized @set:Synchronized
    var sharedState: SharedState = SharedState()

    @Synchronized
    fun commitSharedState(previous: SharedState, next: SharedState): Boolean {
        if (sharedState !== previous) return false
        sharedState = next
        return true
    }

    fun syncNotificationParams() {
        VpnController.notificationParamsFlow.value = NotificationParams(
            title = sharedState.currentProfileName,
            stopText = sharedState.stopText,
            onlyStatisticsProxy = sharedState.onlyStatisticsProxy,
        )
    }

    suspend fun handleToggleAction() {
        val expectedEpoch = VpnController.stopEpoch.get()
        val observed = VpnController.sessionSnapshot
        Phase4Mark.emit("vpn_action_requested", mapOf("action" to "toggle", "source" to "temp_activity", "run_state" to VpnController.runStateFlow.value))
        if (expectedEpoch != VpnController.stopEpoch.get()) return
        when (toggleCommandForSessionState(observed.state)) {
            SessionCommand.STOP -> handleStopServiceAction(observed)
            SessionCommand.SMART_RESUME -> handleSmartResumeAction()
            SessionCommand.START -> handleStartServiceAction(expectedEpoch)
            SessionCommand.NONE -> Unit
        }
    }

    suspend fun handleSmartStopAction() {
        Phase4Mark.emit("vpn_action_requested", mapOf("action" to "smart_stop", "source" to "temp_activity", "run_state" to VpnController.runStateFlow.value))
        tilePlugin?.let { it.handleSmartStop(); return }
        VpnController.smartStop()
    }

    suspend fun handleSmartResumeAction() {
        Phase4Mark.emit("vpn_action_requested", mapOf("action" to "smart_resume", "source" to "temp_activity", "run_state" to VpnController.runStateFlow.value))
        tilePlugin?.let { it.handleSmartResume(); return }
        handleManualResume(VpnController.stopEpoch.get())
    }

    suspend fun handleManualResume(expectedEpoch: Long = VpnController.stopEpoch.get()): Boolean {
        commandLock.withLock {
            if (VpnController.stopEpoch.get() != expectedEpoch) return false
            if (pendingStartEpoch != null) {
                GlobalState.application.showToast(ManualResumeResult.BUSY.notice())
                return false
            }
            pendingStartEpoch = expectedEpoch
        }
        val outcome = try {
            resumeExistingSession(
                current = { VpnController.stopEpoch.get() == expectedEpoch },
                snapshot = { VpnController.sessionSnapshot },
                prepare = {
                    Phase4Mark.emit("vpn_permission_begin", mapOf("permission" to "vpn"))
                    val granted = appPlugin?.prepareVpnAwait(true) ?: (VpnService.prepare(GlobalState.application) == null)
                    Phase4Mark.emit("vpn_permission_result", mapOf("permission" to "vpn", "granted" to granted))
                    granted
                },
                resume = { target ->
                    commandLock.withLock {
                        permissionIntentIsCurrent(expectedEpoch, pendingStartEpoch, VpnController.stopEpoch.get()) &&
                            VpnController.smartResume(target.sessionId, target.startedAt) > 0L
                    }
                },
            )
        } finally {
            withContext(NonCancellable) {
                commandLock.withLock { if (pendingStartEpoch == expectedEpoch) pendingStartEpoch = null }
            }
        }
        if (expectedEpoch != VpnController.stopEpoch.get()) return false
        outcome.notice()?.let { GlobalState.application.showToast(it) }
        return outcome == ManualResumeResult.RESUMED
    }

    suspend fun handleStartServiceAction(expectedEpoch: Long = VpnController.stopEpoch.get()) {
        if (expectedEpoch != VpnController.stopEpoch.get()) return
        Phase4Mark.emit("vpn_action_requested", mapOf("action" to "start", "source" to "android_action", "run_state" to VpnController.runStateFlow.value))
        if (!canAttemptExplicitStartAfterReconcile(VpnController.runStateFlow.value, VpnController.sessionSnapshot.state)) return
        if (expectedEpoch != VpnController.stopEpoch.get()) return
        tilePlugin?.let { it.handleStart(expectedEpoch); return }
        sharedState = GlobalState.application.sharedState
        setupAndStart(expectedEpoch)
    }

    fun handleStickyRestart() {
        GlobalState.launch {
            val epoch = VpnController.stopEpoch.get()
            if (VpnController.sessionSnapshot.state != SessionState.STOPPED) return@launch
            val loaded = GlobalState.application.sharedState
            val started = if (loaded.vpnOptions != null) {
                sharedState = loaded
                setupAndStart(epoch, showToast = false)
            } else {
                false
            }
            if (!started) {
                VpnController.runLock.withLock {
                    if (VpnController.sessionSnapshot.state == SessionState.STOPPED &&
                        VpnController.activeService?.isOperational() == false
                    ) {
                        VpnController.stopPhysicalLocked(GlobalState.application)
                        VpnController.detachActiveServiceLocked()
                    }
                }
            }
        }
    }

    suspend fun handleStopServiceAction(
        observed: SessionSnapshot = VpnController.sessionSnapshot,
        notificationTarget: String? = null,
    ) {
        Phase4Mark.emit("vpn_action_requested", mapOf("action" to "stop", "source" to "android_action", "run_state" to VpnController.runStateFlow.value))
        val stopped = try {
            stopServiceAndAwait(observed, notificationTarget)
        } finally {
            tilePlugin?.handleSync()
        }
        if (stopped) GlobalState.application.showToast(sharedState.stopTip)
    }

    suspend fun handleStartService(
        expectedEpoch: Long = VpnController.stopEpoch.get(),
        showToast: Boolean = true,
    ): Boolean {
        if (expectedEpoch != VpnController.stopEpoch.get()) return false
        if (!canAttemptExplicitStartAfterReconcile(VpnController.runStateFlow.value, VpnController.sessionSnapshot.state)) return false
        commandLock.withLock {
            if (expectedEpoch != VpnController.stopEpoch.get() || pendingStartEpoch != null ||
                !canAttemptExplicitStart(VpnController.runStateFlow.value)
            ) return false
            pendingStartEpoch = expectedEpoch
        }
        try {
            val options = sharedState.vpnOptions ?: return false
            val plugin = appPlugin
            if (plugin != null) {
                Phase4Mark.emit("vpn_permission_begin", mapOf("permission" to "notification"))
                val notificationReady = plugin.requestNotificationsPermissionAwait()
                Phase4Mark.emit("vpn_permission_result", mapOf("permission" to "notification", "granted" to notificationReady))
                Phase4Mark.emit("vpn_permission_begin", mapOf("permission" to "vpn"))
                val vpnPrepared = plugin.prepareVpnAwait(options.enable)
                Phase4Mark.emit("vpn_permission_result", mapOf("permission" to "vpn", "granted" to vpnPrepared))
                if (!vpnPrepared) return false
            } else if (options.enable) {
                Phase4Mark.emit("vpn_permission_begin", mapOf("permission" to "vpn"))
                val intent = VpnService.prepare(GlobalState.application)
                Phase4Mark.emit("vpn_permission_result", mapOf("permission" to "vpn", "granted" to (intent == null)))
                if (intent != null) return false
            }
            return commandLock.withLock {
                if (!permissionIntentIsCurrent(expectedEpoch, pendingStartEpoch, VpnController.stopEpoch.get())) return@withLock false
                val result = VpnController.startService(options)
                Phase4Mark.emit("vpn_service_result", mapOf("action" to "start", "success" to result.success, "run_time" to result.runTime, "error_code" to result.errorCode))
                if (result.success && result.runTime > 0L) {
                    return@withLock startAcknowledged(VpnController.sessionSnapshot.state)
                }
                val notice = startFailureNotice(result, permissionIntentIsCurrent(expectedEpoch, pendingStartEpoch, VpnController.stopEpoch.get()))
                GlobalState.log("Start failed: ${result.errorCode} ${notice.orEmpty()}")
                if (showToast) notice?.let { GlobalState.application.showToast(it) }
                false
            }
        } catch (e: Exception) {
            if (expectedEpoch == VpnController.stopEpoch.get() && e !is kotlinx.coroutines.CancellationException) {
                BetaDiagnostics.signal("command_readback_unknown")
            }
            return false
        } finally {
            withContext(NonCancellable) {
                commandLock.withLock { if (pendingStartEpoch == expectedEpoch) pendingStartEpoch = null }
            }
        }
    }

    private suspend fun setupAndStart(expectedEpoch: Long, showToast: Boolean = true): Boolean {
        syncNotificationParams()
        val initParams = mutableMapOf<String, Any>(
            "home-dir" to GlobalState.application.filesDir.path,
            "version" to android.os.Build.VERSION.SDK_INT,
        )
        runCatching {
            val preferences = GlobalState.application.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            JsonParser.parseString(preferences.getString("flutter.config", null)).asJsonObject.get("currentProfileId").asLong
        }.getOrNull()?.let { initParams["profile-id"] = it }
        val setupResult = SettingsCoordinator.quickSetup(Gson().toJson(initParams), Gson().toJson(sharedState.setupParams))
        if (!setupResult.success) {
            GlobalState.log("Setup failed: ${setupResult.errorCode} ${setupResult.message}")
            if (showToast) {
                setupResult.message?.takeIf { it.isNotEmpty() }?.let { GlobalState.application.showToast(it) }
            }
            return false
        }
        val started = handleStartService(expectedEpoch, showToast = showToast)
        if (started && showToast) GlobalState.application.showToast(sharedState.startTip)
        return started
    }

    suspend fun stopServiceAndAwait(
        cached: SessionSnapshot = VpnController.sessionSnapshot,
        notificationTarget: String? = null,
    ): Boolean {
        if (notificationTarget == null) VpnController.stopEpoch.incrementAndGet()
        return commandLock.withLock {
            if (notificationTarget == null) pendingStartEpoch = null
            val current = VpnController.sessionSnapshot
            when (stopRequestAction(cached, current, notificationTarget)) {
                StopRequestAction.CANCEL_AND_CHECK_RECOVERY -> if (current.sessionId != 0L) return@withLock false
                StopRequestAction.WAIT_FOR_TRANSITION -> return@withLock false
                StopRequestAction.FULL_STOP -> if (notificationTarget != null) {
                    VpnController.stopEpoch.incrementAndGet()
                    pendingStartEpoch = null
                }
            }
            val result = VpnController.stopSession(current.sessionId)
            Phase4Mark.emit("vpn_service_result", mapOf("action" to "stop", "success" to result.success, "error_code" to result.errorCode))
            result.success && VpnController.sessionSnapshot.state == SessionState.STOPPED
        }
    }
}
