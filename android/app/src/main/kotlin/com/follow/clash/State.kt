package com.follow.clash

import android.net.VpnService
import com.follow.clash.common.GlobalState
import com.follow.clash.common.Phase4Mark
import com.follow.clash.common.BetaDiagnostics
import com.follow.clash.models.SharedState
import com.follow.clash.plugins.AppPlugin
import com.follow.clash.plugins.TilePlugin
import com.follow.clash.service.models.NotificationParams
import com.follow.clash.service.models.ServiceErrorCode
import com.follow.clash.service.models.ServiceOperationResult
import com.follow.clash.service.models.SessionSnapshot
import com.follow.clash.service.models.SessionState
import com.follow.clash.service.models.notificationStopData
import com.google.gson.Gson
import io.flutter.embedding.engine.FlutterEngine
import java.util.Locale
import java.util.concurrent.atomic.AtomicLong
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

enum class RunState {
    START, PENDING, STOP
}

internal fun runStateForSessionState(state: String): RunState = when (state) {
    SessionState.RUNNING -> RunState.START
    SessionState.STARTING, SessionState.STOPPING -> RunState.PENDING
    SessionState.PAUSED, SessionState.STOPPED -> RunState.STOP
    else -> RunState.STOP
}

internal enum class SessionCommand {
    START, STOP, SMART_RESUME, NONE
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
    // A confirmed profile may still be retried. Never expose a raw listener error.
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
    SessionState.STOPPING -> if (errorCode != null) StopRequestAction.FULL_STOP
        else StopRequestAction.WAIT_FOR_TRANSITION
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
    if (fresh.state != SessionState.STOPPED && cached.sessionId != 0L &&
        cached.sessionId != fresh.sessionId) return StopRequestAction.WAIT_FOR_TRANSITION
    return stopRequestActionForSessionState(fresh.state, fresh.lastErrorCode)
}

internal fun canAttemptExplicitStart(runState: RunState): Boolean =
    runState != RunState.PENDING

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

object State {

    val runLock = Mutex()
    private val stopEpoch = AtomicLong(0)
    val currentStopEpoch: Long get() = stopEpoch.get()
    private var pendingStartEpoch: Long? = null

    var runTime: Long = 0

    @Volatile var sessionSnapshot: SessionSnapshot = SessionSnapshot.stopped()

    @get:Synchronized @set:Synchronized
    var sharedState: SharedState = SharedState()

    @Synchronized
    fun commitSharedState(previous: SharedState, next: SharedState): Boolean {
        if (sharedState !== previous) return false
        sharedState = next
        return true
    }

    val runStateFlow: MutableStateFlow<RunState> = MutableStateFlow(RunState.STOP)

    var flutterEngine: FlutterEngine? = null

    val appPlugin: AppPlugin?
        get() = flutterEngine?.plugin<AppPlugin>()

    val tilePlugin: TilePlugin?
        get() = flutterEngine?.plugin<TilePlugin>()

    suspend fun handleToggleAction() {
        val expectedEpoch = currentStopEpoch
        val observed = handleSyncState() ?: return
        Phase4Mark.emit(
            "vpn_action_requested",
            mapOf("action" to "toggle", "source" to "temp_activity", "run_state" to runStateFlow.value),
        )
        if (expectedEpoch != currentStopEpoch) return
        when (toggleCommandForSessionState(observed.state)) {
            SessionCommand.STOP -> handleStopServiceAction(observed)
            SessionCommand.SMART_RESUME -> handleSmartResumeAction()
            SessionCommand.START -> handleStartServiceAction(expectedEpoch)
            SessionCommand.NONE -> Unit
        }
    }

    suspend fun handleSmartStopAction() {
        Phase4Mark.emit(
            "vpn_action_requested",
            mapOf("action" to "smart_stop", "source" to "temp_activity", "run_state" to runStateFlow.value),
        )
        if (flutterEngine != null) {
            tilePlugin?.handleSmartStop()
            return
        }
        Service.bind()
        Service.smartStop()
        handleSyncState()
    }

    suspend fun handleSmartResumeAction() {
        Phase4Mark.emit(
            "vpn_action_requested",
            mapOf("action" to "smart_resume", "source" to "temp_activity", "run_state" to runStateFlow.value),
        )
        if (flutterEngine != null) {
            tilePlugin?.handleSmartResume()
            return
        }
        handleManualResume(currentStopEpoch)
    }

    suspend fun handleManualResume(expectedEpoch: Long): Boolean {
        runLock.withLock {
            if (currentStopEpoch != expectedEpoch) return false
            if (pendingStartEpoch != null) {
                GlobalState.application.showToast(ManualResumeResult.BUSY.notice())
                return false
            }
            pendingStartEpoch = expectedEpoch
        }
        val outcome = try {
            resumeExistingSession(
                current = { currentStopEpoch == expectedEpoch },
                snapshot = ::handleSyncState,
                prepare = {
                    Phase4Mark.emit("vpn_permission_begin", mapOf("permission" to "vpn"))
                    val granted = appPlugin?.prepareVpnAwait(true)
                        ?: (VpnService.prepare(GlobalState.application) == null)
                    Phase4Mark.emit(
                        "vpn_permission_result", mapOf("permission" to "vpn", "granted" to granted),
                    )
                    granted
                },
                resume = { target ->
                    runLock.withLock {
                        permissionIntentIsCurrent(expectedEpoch, pendingStartEpoch, currentStopEpoch) &&
                            Service.smartResume(target) > 0L
                    }
                },
            )
        } finally {
            runLock.withLock {
                if (pendingStartEpoch == expectedEpoch) pendingStartEpoch = null
            }
        }
        if (expectedEpoch != currentStopEpoch) return false
        outcome.notice()?.let { GlobalState.application.showToast(it) }
        return outcome == ManualResumeResult.RESUMED
    }

    suspend fun handleSyncState(): SessionSnapshot? {
        return runLock.withLock {
            Service.bind()
            Service.getSessionSnapshot()
                .onSuccess(::applySnapshot)
                .onFailure { GlobalState.log("Session snapshot unavailable: ${it.message}") }
                .getOrNull()
        }
    }

    private suspend fun reconcilePendingBeforeExplicitStart(): Boolean {
        val localState = runStateFlow.value
        if (localState != RunState.PENDING) return canAttemptExplicitStart(localState)
        val snapshot = handleSyncState()
        return canAttemptExplicitStartAfterReconcile(localState, snapshot?.state)
    }

    suspend fun handleServiceLifecycleSignal() {
        repeat(6) {
            handleSyncState()
            if (isTerminalSessionState(sessionSnapshot.state)) {
                tilePlugin?.handleSync()
                return
            }
            delay(250L)
        }
        tilePlugin?.handleSync()
    }

    private fun applySnapshot(snapshot: SessionSnapshot) {
        sessionSnapshot = snapshot
        runTime = snapshot.takeIf { it.state == SessionState.RUNNING }?.startedAt ?: 0L
        val runState = runStateForSessionState(snapshot.state)
        Phase4Mark.emit(
            "vpn_snapshot",
            mapOf(
                "layer" to "android_app",
                "state" to snapshot.state,
                "session_id" to snapshot.sessionId,
                "started_at" to snapshot.startedAt,
                "smart_paused" to snapshot.smartPaused,
                "run_state" to runState,
                "run_time" to runTime,
            ),
        )
        runStateFlow.tryEmit(runState)
    }

    suspend fun handleStartServiceAction(expectedEpoch: Long = currentStopEpoch) {
        if (expectedEpoch != currentStopEpoch) return
        Service.bind()
        Service.clearTaskRemovalStop()
        Phase4Mark.emit(
            "vpn_action_requested",
            mapOf("action" to "start", "source" to "android_action", "run_state" to runStateFlow.value),
        )
        if (!reconcilePendingBeforeExplicitStart()) {
            return
        }
        if (expectedEpoch != currentStopEpoch) return
        tilePlugin?.handleStart(expectedEpoch)
        if (flutterEngine != null) {
            return
        }
        startServiceWithPref(expectedEpoch)
    }

    suspend fun handleStopServiceAction(
        observed: SessionSnapshot = sessionSnapshot,
        notificationTarget: String? = null,
    ) {
        Phase4Mark.emit(
            "vpn_action_requested",
            mapOf("action" to "stop", "source" to "android_action", "run_state" to runStateFlow.value),
        )
        // Android owns this command. A delayed notification must never
        // dispatch another stop against whichever session is running then.
        val stopped = try {
            stopServiceAndAwait(observed, notificationTarget)
        } finally {
            tilePlugin?.handleSync()
        }
        if (stopped) {
            GlobalState.application.showToast(sharedState.stopTip)
        }
    }

    suspend fun handleStartService(expectedEpoch: Long = stopEpoch.get()): Boolean {
        if (expectedEpoch != stopEpoch.get()) return false
        // Always re-check VPN preparation. Android grants VPN ownership to only
        // one package at a time, so a cached RUNNING state does not prove that
        // this package is still the prepared VPN application.
        if (!reconcilePendingBeforeExplicitStart()) return false
        runLock.withLock {
            if (expectedEpoch != stopEpoch.get() || pendingStartEpoch != null ||
                !canAttemptExplicitStart(runStateFlow.value)) {
                return false
            }
            pendingStartEpoch = expectedEpoch
            if (runStateFlow.value == RunState.STOP) {
                runStateFlow.tryEmit(RunState.PENDING)
            }
        }
        // Lock released — wait for permissions without blocking other operations
        try {
            val options = sharedState.vpnOptions
            if (options == null) {
                runLock.withLock {
                    if (permissionIntentIsCurrent(expectedEpoch, pendingStartEpoch, stopEpoch.get())) {
                        applySnapshot(sessionSnapshot)
                    }
                }
                return false
            }

            val appPlugin = flutterEngine?.plugin<AppPlugin>()
            if (appPlugin != null) {
                Phase4Mark.emit("vpn_permission_begin", mapOf("permission" to "notification"))
                val notificationReady = appPlugin.requestNotificationsPermissionAwait()
                Phase4Mark.emit(
                    "vpn_permission_result",
                    mapOf("permission" to "notification", "granted" to notificationReady),
                )
                if (!notificationReady) {
                    // 通知权限拒绝不阻断启动，继续
                }
                Phase4Mark.emit("vpn_permission_begin", mapOf("permission" to "vpn"))
                val vpnPrepared = appPlugin.prepareVpnAwait(options.enable)
                Phase4Mark.emit(
                    "vpn_permission_result",
                    mapOf("permission" to "vpn", "granted" to vpnPrepared),
                )
                if (!vpnPrepared) {
                    runLock.withLock {
                        if (pendingStartEpoch == expectedEpoch && stopEpoch.get() == expectedEpoch) {
                            applySnapshot(sessionSnapshot)
                        }
                    }
                    return false
                }
            } else {
                Phase4Mark.emit("vpn_permission_begin", mapOf("permission" to "vpn"))
                val intent = VpnService.prepare(GlobalState.application)
                Phase4Mark.emit(
                    "vpn_permission_result",
                    mapOf("permission" to "vpn", "granted" to (intent == null)),
                )
                if (intent != null) {
                    runLock.withLock {
                        if (pendingStartEpoch == expectedEpoch && stopEpoch.get() == expectedEpoch) {
                            applySnapshot(sessionSnapshot)
                        }
                    }
                    return false
                }
            }

            // Re-acquire lock and commit. START is also intentional here: the
            // remote layer must validate that its RUNNING session still has an
            // operational TUN before it may return success.
            return runLock.withLock {
                if (!permissionIntentIsCurrent(expectedEpoch, pendingStartEpoch, stopEpoch.get())) {
                    return@withLock false
                }
                startServiceLocked(expectedEpoch)
            }
        } catch (e: Exception) {
            runLock.withLock {
                if (permissionIntentIsCurrent(expectedEpoch, pendingStartEpoch, stopEpoch.get())) {
                    applySnapshot(sessionSnapshot)
                }
            }
            return false
        } finally {
            runLock.withLock {
                if (pendingStartEpoch == expectedEpoch) pendingStartEpoch = null
            }
        }
    }

    private fun startServiceWithPref(expectedEpoch: Long) {
        GlobalState.launch {
            if (expectedEpoch != currentStopEpoch) return@launch
            sharedState = GlobalState.application.sharedState
            setupAndStart(expectedEpoch)
        }
    }

    suspend fun syncState() {
        Service.updateNotificationParams(
            NotificationParams(
                title = sharedState.currentProfileName,
                stopText = sharedState.stopText,
                onlyStatisticsProxy = sharedState.onlyStatisticsProxy
            )
        )
    }

    private suspend fun setupAndStart(expectedEpoch: Long) {
        Service.bind()
        syncState()
        val initParams = mutableMapOf<String, Any>()
        initParams["home-dir"] = GlobalState.application.filesDir.path
        initParams["version"] = android.os.Build.VERSION.SDK_INT
        // Notification/tile starts have no Dart owner. Never infer the
        // requested subscription from the most recent global YAML.
        runCatching {
            val preferences = GlobalState.application.getSharedPreferences(
                "FlutterSharedPreferences", android.content.Context.MODE_PRIVATE,
            )
            com.google.gson.JsonParser.parseString(
                preferences.getString("flutter.config", null),
            ).asJsonObject.get("currentProfileId").asLong
        }.getOrNull()?.let { initParams["profile-id"] = it }
        val initParamsString = Gson().toJson(initParams)
        val setupParamsString = Gson().toJson(sharedState.setupParams)
        val setupResult = Service.quickSetup(
            initParamsString,
            setupParamsString,
        )
        if (!setupResult.success) {
            GlobalState.log("Setup failed: ${setupResult.errorCode} ${setupResult.message}")
            setupResult.message?.takeIf { it.isNotEmpty() }?.let {
                GlobalState.application.showToast(it)
            }
            runLock.withLock {
                if (expectedEpoch == stopEpoch.get()) {
                    Service.getSessionSnapshot().onSuccess(::applySnapshot)
                }
            }
            return
        }
        if (handleStartService(expectedEpoch)) {
            GlobalState.application.showToast(sharedState.startTip)
        }
    }

    private suspend fun startServiceSafely(): Boolean {
        return handleStartService()
    }

    private suspend fun startServiceLocked(expectedEpoch: Long): Boolean {
        try {
            val options = sharedState.vpnOptions
            if (options == null) {
                runTime = 0L
                runStateFlow.tryEmit(RunState.STOP)
                return false
            }

            val result = Service.startService(options, runTime)
            Phase4Mark.emit(
                "vpn_service_result",
                mapOf(
                    "action" to "start",
                    "success" to result.success,
                    "run_time" to result.runTime,
                    "error_code" to result.errorCode,
                ),
            )
            if (result.success && result.runTime > 0L) {
                val snapshot = awaitStartSnapshot(expectedEpoch)
                if (snapshot != null) {
                    applySnapshot(snapshot)
                    return startAcknowledged(snapshot.state)
                }
                GlobalState.log("Started, but session snapshot remains unavailable")
                runStateFlow.tryEmit(RunState.PENDING)
                return false
            }

            if (result.errorCode == ServiceErrorCode.SERVICE_DISCONNECTED) {
                val snapshot = awaitStartSnapshot(expectedEpoch)
                if (snapshot != null) {
                    applySnapshot(snapshot)
                    when (snapshot.state) {
                        SessionState.RUNNING, SessionState.PAUSED -> return true
                        SessionState.STARTING -> return false
                        SessionState.STOPPED -> Unit
                    }
                } else {
                    GlobalState.log("Start result is unknown; keeping pending until snapshot can be reconciled")
                    runStateFlow.tryEmit(RunState.PENDING)
                    return false
                }
            }

            val notice = startFailureNotice(
                result, permissionIntentIsCurrent(expectedEpoch, pendingStartEpoch, stopEpoch.get()),
            )
            GlobalState.log("Start failed: ${result.errorCode} ${notice.orEmpty()}")
            notice?.let { GlobalState.application.showToast(it) }

            runTime = 0L
            runStateFlow.tryEmit(RunState.STOP)
            return false
        } catch (e: Exception) {
            if (expectedEpoch == stopEpoch.get() && e !is kotlinx.coroutines.CancellationException) {
                BetaDiagnostics.signal("command_readback_unknown")
            }
            GlobalState.log("Start state reconciliation failed: ${e.message}")
            runStateFlow.tryEmit(RunState.PENDING)
            return false
        }
    }

    private suspend fun awaitStartSnapshot(expectedEpoch: Long): SessionSnapshot? {
        repeat(4) { attempt ->
            Service.getSessionSnapshot().getOrNull()?.let { snapshot ->
                if (snapshot.state != SessionState.STARTING || attempt == 3) {
                    if (snapshot.state == SessionState.STARTING && expectedEpoch == stopEpoch.get()) {
                        BetaDiagnostics.signal("command_readback_unknown")
                    }
                    return snapshot
                }
            }
            delay(750L)
        }
        if (expectedEpoch == stopEpoch.get()) BetaDiagnostics.signal("command_readback_unknown")
        return null
    }

    fun handleStopService() {
        GlobalState.launch {
            stopServiceAndAwait()
        }
    }

    suspend fun stopServiceAndAwait(
        cached: SessionSnapshot = sessionSnapshot,
        notificationTarget: String? = null,
    ): Boolean {
        if (notificationTarget == null) stopEpoch.incrementAndGet()
        return runLock.withLock {
            if (notificationTarget == null) pendingStartEpoch = null
            // A sticky recovery may be waiting for network while Flutter
            // still sees STOPPED. Only an explicit stop takes this path.
            Service.bind()
            val current = Service.getSessionSnapshot().getOrNull() ?: return@withLock false
            applySnapshot(current)
            when (stopRequestAction(cached, current, notificationTarget)) {
                StopRequestAction.CANCEL_AND_CHECK_RECOVERY -> {
                    // Zero only checks/revokes dormant recovery. It never
                    // stops a listener or disconnects a preparing Core.
                    if (current.sessionId != 0L) return@withLock false
                }
                StopRequestAction.WAIT_FOR_TRANSITION -> {
                    // Another generation owns this session, or the first
                    // stop is still active without a reported error.
                    return@withLock false
                }
                StopRequestAction.FULL_STOP -> if (notificationTarget != null) {
                    stopEpoch.incrementAndGet()
                    pendingStartEpoch = null
                }
            }
            try {
                runStateFlow.tryEmit(RunState.PENDING)
                val result = Service.stopService(current.sessionId)
                Phase4Mark.emit(
                    "vpn_service_result",
                    mapOf(
                        "action" to "stop",
                        "success" to result.success,
                        "error_code" to result.errorCode,
                    ),
                )
                if (result.success) {
                    applySnapshot(
                        Service.getSessionSnapshot().getOrNull()
                            ?: SessionSnapshot.stopped(result.errorCode, result.message)
                    )
                } else {
                    GlobalState.log("Stop failed: ${result.errorCode} ${result.message}")
                    val readback = Service.getSessionSnapshot().onSuccess(::applySnapshot)
                    if (result.errorCode == ServiceErrorCode.SERVICE_DISCONNECTED &&
                        (readback.isFailure || readback.getOrNull()?.state == SessionState.STOPPING)
                    ) BetaDiagnostics.signal("command_readback_unknown")
                }
                result.success && sessionSnapshot.state == SessionState.STOPPED
            } finally {
                if (runStateFlow.value == RunState.PENDING) {
                    runStateFlow.tryEmit(runStateForSessionState(sessionSnapshot.state))
                }
            }
        }
    }
}



