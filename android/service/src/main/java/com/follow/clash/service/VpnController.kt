package com.follow.clash.service

import android.content.Context
import android.content.Intent
import androidx.core.content.ContextCompat
import com.follow.clash.common.BetaDiagnostics
import com.follow.clash.common.GlobalState
import com.follow.clash.common.Phase4Mark
import com.follow.clash.service.models.NotificationParams
import com.follow.clash.service.models.ServiceErrorCode
import com.follow.clash.service.models.ServiceOperationResult
import com.follow.clash.service.models.SessionSnapshot
import com.follow.clash.service.models.SessionState
import com.follow.clash.service.models.VpnOptions
import com.follow.clash.service.models.canResumeSession
import com.follow.clash.service.modules.NetworkConnectionRecoveryPolicy
import com.follow.clash.service.modules.PhysicalNetworkSnapshot
import com.google.gson.JsonParser
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong

enum class RunState {
    START, PENDING, STOP,
}

fun runStateForSessionState(state: String): RunState = when (state) {
    SessionState.RUNNING -> RunState.START
    SessionState.STARTING, SessionState.STOPPING -> RunState.PENDING
    SessionState.PAUSED, SessionState.STOPPED -> RunState.STOP
    else -> RunState.STOP
}

internal fun canReuseRunningSession(state: String, operational: Boolean): Boolean =
    state == SessionState.RUNNING && operational

internal fun disconnectedSessionSnapshot(message: String): SessionSnapshot =
    SessionSnapshot.stopped(ServiceErrorCode.SERVICE_DISCONNECTED, message)

internal fun matchesStopRequest(expected: Long?, current: Long): Boolean =
    expected == null || (expected > 0L && expected == current)

internal suspend fun physicalStop(operation: suspend () -> ServiceOperationResult): ServiceOperationResult =
    try {
        operation()
    } catch (error: Exception) {
        ServiceOperationResult.failure(
            ServiceErrorCode.SERVICE_DISCONNECTED,
            error.message ?: "Physical cleanup failed",
        )
    }

internal fun shouldStopOnTaskRemoved(
    excludeFromRecents: Boolean,
    keepVpnOnTaskRemoved: Boolean = false,
): Boolean = !excludeFromRecents && !keepVpnOnTaskRemoved

internal enum class StartCommandDecision {
    STOP_SELF,
    STICKY_RESTART,
    KEEP_RUNNING,
}

internal fun decideStartCommand(
    hasIntent: Boolean,
    operational: Boolean,
    sessionState: String,
    desiredSessionActive: Boolean,
    hasStickyHandler: Boolean,
): StartCommandDecision {
    if (!operational && sessionState == SessionState.STOPPED) {
        if (!hasIntent && desiredSessionActive && hasStickyHandler) {
            return StartCommandDecision.STICKY_RESTART
        }
        return StartCommandDecision.STOP_SELF
    }
    return StartCommandDecision.KEEP_RUNNING
}

internal fun parseFlutterAppSettingBoolean(configJson: String?, key: String): Boolean? = runCatching {
    if (configJson.isNullOrBlank()) return null
    JsonParser.parseString(configJson).asJsonObject
        .getAsJsonObject("appSettingProps")
        ?.get(key)
        ?.takeIf { it.isJsonPrimitive && it.asJsonPrimitive.isBoolean }
        ?.asBoolean
}.getOrNull()

/** Single Source of Truth for single-process VPN and proxy session lifecycle. */
object VpnController {
    private const val SERVICE_READY_TIMEOUT_MS = 10_000L
    private const val TASK_POLICY_PREFERENCES = "vpn_task_policy"
    private const val KEY_EXCLUDE_FROM_RECENTS = "exclude_from_recents"
    private const val KEY_KEEP_VPN_ON_TASK_REMOVED = "keep_vpn_on_task_removed"
    private const val KEY_DESIRED_SESSION_STATE = "desired_session_state"
    private const val DESIRED_STATE_RUNNING = "RUNNING"
    private const val DESIRED_STATE_STOPPED = "STOPPED"

    val runLock = Mutex()
    val stopEpoch = AtomicLong(0L)
    internal val lifecycle = ServiceLifecycle()
    internal val sessionCounter = AtomicLong(System.currentTimeMillis())

    val isStopBlocked: Boolean get() = lifecycle.isBlocked

    @Volatile var options: VpnOptions? = null
    @Volatile var activeService: IBaseService? = null
    @Volatile var stickyRestartHandler: (() -> Unit)? = null
    @Volatile private var excludeFromRecents: Boolean? = null
    @Volatile private var keepVpnOnTaskRemoved: Boolean? = null
    @Volatile private var desiredSessionActive: Boolean? = null

    internal fun requestStickyRestart() {
        stickyRestartHandler?.invoke()
    }

    suspend fun cleanupIdleStickyService(context: Context = GlobalState.application) {
        val app = context.applicationContext
        runLock.withLock {
            if (sessionSnapshot.state == SessionState.STOPPED) {
                setDesiredSessionActive(app, false, sync = true)
                if (activeService?.isOperational() == false) {
                    stopPhysicalLocked(app)
                    detachActiveServiceLocked()
                }
            }
        }
    }

    val notificationParamsFlow = MutableStateFlow<NotificationParams?>(NotificationParams())
    val notificationSession = MutableStateFlow(SessionSnapshot.stopped())

    private val _sessionSnapshot = MutableStateFlow(SessionSnapshot.stopped())
    val sessionSnapshotFlow: StateFlow<SessionSnapshot> = _sessionSnapshot

    private val _runStateFlow = MutableStateFlow(RunState.STOP)
    val runStateFlow: StateFlow<RunState> = _runStateFlow

    @OptIn(kotlinx.coroutines.ExperimentalCoroutinesApi::class)
    private val handoverDispatcher = Dispatchers.IO.limitedParallelism(1)

    private val initialized = AtomicBoolean(false)
    private val serviceWaitLock = Any()
    private var pendingServiceReady: CompletableDeferred<IBaseService>? = null
    private val networkConnectionRecovery = NetworkConnectionRecoveryPolicy()

    var sessionSnapshot: SessionSnapshot
        get() = _sessionSnapshot.value
        internal set(value) {
            val previous = _sessionSnapshot.value
            if (previous.state != value.state || previous.sessionId != value.sessionId) {
                SettingsCoordinator.onSessionChanged()
            }
            _sessionSnapshot.value = value
            notificationSession.value = value
            _runStateFlow.value = runStateForSessionState(value.state)
            Phase4Mark.emit(
                "vpn_state_transition",
                mapOf(
                    "layer" to "vpn_controller",
                    "old_state" to previous.state,
                    "new_state" to value.state,
                    "session_id" to value.sessionId,
                    "started_at" to value.startedAt,
                    "smart_paused" to value.smartPaused,
                    "error_code" to value.lastErrorCode,
                ),
            )
        }

    fun ensureInitialized(context: Context = GlobalState.application) {
        val app = context.applicationContext
        if (!initialized.compareAndSet(false, true)) return
        runCatching { isExcludeFromRecents(app) }
        runCatching { isKeepVpnOnTaskRemoved(app) }
        runCatching { isDesiredSessionActive(app) }
        NetworkObserver.ensureStarted(app)
        NetworkObserver.addUnderlyingModeListener { mode ->
            (activeService as? VpnService)?.applyUnderlyingNetworkMode(mode)
        }
        NetworkObserver.addPhysicalListener { onPhysicalNetworkHandover(it) }
        SmartPauseController.ensureInitialized(app)
        SettingsCoordinator.ensureInitialized(app)
    }

    private fun readTaskPolicyBoolean(context: Context, prefKey: String, flutterKey: String): Boolean {
        val app = context.applicationContext
        val taskPrefs = app.getSharedPreferences(TASK_POLICY_PREFERENCES, Context.MODE_PRIVATE)
        return if (taskPrefs.contains(prefKey)) {
            taskPrefs.getBoolean(prefKey, false)
        } else {
            val flutterConfig = app
                .getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                .getString("flutter.config", null)
            parseFlutterAppSettingBoolean(flutterConfig, flutterKey) ?: false
        }
    }

    private fun writeTaskPolicyBoolean(context: Context, prefKey: String, value: Boolean) {
        context.applicationContext.getSharedPreferences(TASK_POLICY_PREFERENCES, Context.MODE_PRIVATE)
            .edit().putBoolean(prefKey, value).apply()
    }

    fun setExcludeFromRecents(context: Context, hidden: Boolean) {
        excludeFromRecents = hidden
        writeTaskPolicyBoolean(context, KEY_EXCLUDE_FROM_RECENTS, hidden)
    }

    fun isExcludeFromRecents(context: Context): Boolean =
        excludeFromRecents ?: readTaskPolicyBoolean(context, KEY_EXCLUDE_FROM_RECENTS, "hidden")
            .also { excludeFromRecents = it }

    fun setKeepVpnOnTaskRemoved(context: Context, keep: Boolean) {
        keepVpnOnTaskRemoved = keep
        writeTaskPolicyBoolean(context, KEY_KEEP_VPN_ON_TASK_REMOVED, keep)
    }

    fun isKeepVpnOnTaskRemoved(context: Context): Boolean =
        keepVpnOnTaskRemoved ?: readTaskPolicyBoolean(context, KEY_KEEP_VPN_ON_TASK_REMOVED, "keepVpnOnTaskRemoved")
            .also { keepVpnOnTaskRemoved = it }

    internal fun setDesiredSessionActive(context: Context, active: Boolean, sync: Boolean = false) {
        desiredSessionActive = active
        val value = if (active) DESIRED_STATE_RUNNING else DESIRED_STATE_STOPPED
        runCatching {
            val editor = context.applicationContext
                .getSharedPreferences(TASK_POLICY_PREFERENCES, Context.MODE_PRIVATE)
                .edit().putString(KEY_DESIRED_SESSION_STATE, value)
            if (sync) editor.commit() else editor.apply()
        }
    }

    internal fun isDesiredSessionActive(context: Context): Boolean =
        desiredSessionActive ?: runCatching {
            context.applicationContext
                .getSharedPreferences(TASK_POLICY_PREFERENCES, Context.MODE_PRIVATE)
                .getString(KEY_DESIRED_SESSION_STATE, DESIRED_STATE_STOPPED) == DESIRED_STATE_RUNNING
        }.getOrDefault(false).also { desiredSessionActive = it }

    private fun onPhysicalNetworkHandover(snapshot: PhysicalNetworkSnapshot) {
        val active = sessionSnapshot.state == SessionState.RUNNING || sessionSnapshot.state == SessionState.PAUSED
        val reason = synchronized(networkConnectionRecovery) {
            networkConnectionRecovery.observe(
                snapshot,
                closeConnections = true, // Never gated on smartPauseConfig.closeConnections (STAB-054)
                sessionActive = active,
            )
        } ?: return
        GlobalState.launch(handoverDispatcher) {
            Phase4Mark.emit(
                "network_handover_close_connections",
                mapOf("network_generation" to snapshot.generation, "network_type" to snapshot.transport, "reason" to reason.name),
            )
            val resolverReset = coreLifecycleAction("resetConnections")
            val closed = coreLifecycleAction("closeConnections")
            GlobalState.log("Network connection recovery reason=${reason.name} resolver=$resolverReset connections=$closed")
            Phase4Mark.emit(
                "network_handover_close_connections_complete",
                mapOf("result" to closed, "resolver_reset" to resolverReset, "reason" to reason.name),
            )
        }
    }

    fun onServiceCreated(service: IBaseService) {
        synchronized(serviceWaitLock) {
            activeService = service
            pendingServiceReady?.complete(service)
            pendingServiceReady = null
        }
    }

    fun onServiceDestroyed(service: IBaseService) {
        val wasActive = synchronized(serviceWaitLock) {
            if (activeService === service) {
                activeService = null; pendingServiceReady?.cancel(); pendingServiceReady = null; true
            } else false
        }
        if (!wasActive) return
        val app = (service as? Context)?.applicationContext ?: runCatching { GlobalState.application }.getOrNull() ?: return
        GlobalState.launch {
            runLock.withLock {
                if (activeService != null) return@withLock
                val state = sessionSnapshot.state
                if (state == SessionState.RUNNING || state == SessionState.PAUSED) {
                    BetaDiagnostics.signal("session_service_lost")
                    stopPhysicalLocked(app)
                    options = null
                    applySession(app, disconnectedSessionSnapshot("Service destroyed"))
                }
            }
        }
    }

    fun onVpnRevoked(service: VpnService) {
        val (sessionId, done, owner) = synchronized(lifecycle) {
            val id = sessionSnapshot.sessionId
            if (activeService !== service || id == 0L || sessionSnapshot.state == SessionState.STOPPED || isStopBlocked) null
            else Triple(id, lifecycle.stopping(), lifecycle.currentAccess)
        } ?: return
        Phase4Mark.emit("vpn_revoked")
        GlobalState.launch {
            try {
                runLock.withLock {
                    if (owner !== lifecycle.currentAccess) return@withLock
                    val active = activeService === service &&
                        sessionSnapshot.sessionId == sessionId && sessionSnapshot.state != SessionState.STOPPED
                    if (active) {
                        setDesiredSessionActive(service.applicationContext, false, sync = true)
                        physicalStop { service.stop() }
                        detachActiveServiceLocked()
                        options = null
                        applySession(
                            service.applicationContext,
                            SessionSnapshot.stopped(ServiceErrorCode.VPN_REVOKED, "VPN ownership was revoked by Android"),
                        )
                    }
                }
            } finally {
                done.complete(Unit)
            }
        }
    }

    fun onTaskRemoved(context: Context) {
        val app = context.applicationContext
        ensureInitialized(app)
        val exclude = isExcludeFromRecents(app)
        val keep = isKeepVpnOnTaskRemoved(app)
        if (!shouldStopOnTaskRemoved(exclude, keep)) {
            val phase = if (exclude) "ignored_exclude_from_recents" else "ignored_keep_vpn_setting"
            GlobalState.log("Ignoring onTaskRemoved: $phase")
            Phase4Mark.emit(
                "vpn_task_removed",
                mapOf("phase" to phase, "state" to sessionSnapshot.state),
            )
            return
        }
        lifecycle.invalidate()
        setDesiredSessionActive(app, false)
        SmartPauseController.resetAllRetries()
        Phase4Mark.emit("vpn_task_removed", mapOf("phase" to "stop_requested", "state" to sessionSnapshot.state))
        GlobalState.launch {
            runLock.withLock {
                setDesiredSessionActive(app, false, sync = true)
                val result = VpnSessionOps.stopActiveSessionLocked(app)
                Phase4Mark.emit("vpn_task_removed", mapOf("phase" to "stop_complete", "success" to result.success))
            }
        }
    }

    internal suspend fun startAndAwaitPhysicalService(context: Context, nextOptions: VpnOptions): IBaseService? {
        val expectedClass = if (nextOptions.enable) VpnService::class.java else CommonService::class.java
        val current = activeService
        if (current != null && expectedClass.isInstance(current)) return current
        if (current != null) {
            if (!stopPhysicalLocked(context).success) return null
            detachActiveServiceLocked()
        }
        val ready = CompletableDeferred<IBaseService>()
        synchronized(serviceWaitLock) {
            val existing = activeService
            if (existing != null && expectedClass.isInstance(existing)) return existing
            pendingServiceReady?.cancel()
            pendingServiceReady = ready
        }
        val started = runCatching {
            ContextCompat.startForegroundService(context, Intent(context, expectedClass))
        }.isSuccess
        if (!started) {
            synchronized(serviceWaitLock) { if (pendingServiceReady === ready) pendingServiceReady = null }
            return null
        }
        return withTimeoutOrNull(SERVICE_READY_TIMEOUT_MS) { ready.await() }.also { resolved ->
            if (resolved == null) synchronized(serviceWaitLock) {
                if (pendingServiceReady === ready) pendingServiceReady = null
            }
        }
    }

    internal fun detachActiveServiceLocked() {
        synchronized(serviceWaitLock) {
            activeService = null
            pendingServiceReady?.cancel()
            pendingServiceReady = null
        }
    }

    internal suspend fun stopPhysicalLocked(context: Context, timeoutMillis: Long = 10_000L): ServiceOperationResult =
        physicalStop {
            val current = activeService
            if (current != null) {
                withTimeoutOrNull(timeoutMillis) { current.stop() }
                    ?: ServiceOperationResult.failure(ServiceErrorCode.SERVICE_DISCONNECTED, "Physical service stop timed out")
            } else {
                if (setCoreListeners(false)) ServiceOperationResult.success()
                else ServiceOperationResult.failure(ServiceErrorCode.INTERNAL_ERROR, "Core listener cleanup failed")
            }
        }

    internal fun applySession(context: Context, snapshot: SessionSnapshot) {
        when (snapshot.state) {
            SessionState.RUNNING, SessionState.PAUSED -> setDesiredSessionActive(context, true, sync = true)
            SessionState.STOPPED -> {
                setDesiredSessionActive(context, false, sync = true)
                SettingsCoordinator.discardRuntime()
                SmartPauseController.onSessionStopped()
                synchronized(networkConnectionRecovery) { networkConnectionRecovery.reset() }
            }
        }
        sessionSnapshot = snapshot
        SmartPauseController.updateForegroundAppObserver()
    }

    suspend fun startService(
        nextOptions: VpnOptions,
        runTime: Long = 0L,
        context: Context = GlobalState.application,
    ): ServiceOperationResult {
        val app = context.applicationContext
        ensureInitialized(app)
        if (restorePending(app.filesDir)) {
            return ServiceOperationResult.failure(ServiceErrorCode.INTERNAL_ERROR, "Backup restore pending")
        }
        val start = lifecycle.start()
        SmartPauseController.resetAllRetries()
        Phase4Mark.emit("vpn_service_dispatch", mapOf("action" to "start", "state" to sessionSnapshot.state, "run_time" to runTime))
        start.previousStop?.await()
        return runLock.withLock {
            VpnSessionOps.startServiceLocked(app, nextOptions, runTime, start)
        }
    }

    suspend fun stopSession(expectedSessionId: Long? = null, context: Context = GlobalState.application): ServiceOperationResult {
        val app = context.applicationContext
        ensureInitialized(app)
        val request = synchronized(lifecycle) {
            if (!matchesStopRequest(expectedSessionId, sessionSnapshot.sessionId)) return@synchronized null
            lifecycle.stopping() to lifecycle.currentAccess
        } ?: return ServiceOperationResult.failure(ServiceErrorCode.INTERNAL_ERROR, "Stale stop")
        val (done, owner) = request
        return withContext(NonCancellable) {
            try {
                runLock.withLock {
                    if (owner !== lifecycle.currentAccess || (sessionSnapshot.state != SessionState.STOPPED &&
                            !matchesStopRequest(expectedSessionId, sessionSnapshot.sessionId))
                    ) {
                        return@withLock ServiceOperationResult.failure(ServiceErrorCode.INTERNAL_ERROR, "Superseded stop")
                    }
                    SmartPauseController.resetAllRetries()
                    setDesiredSessionActive(app, false, sync = true)
                    val res = VpnSessionOps.stopActiveSessionLocked(app)
                    if (res.success) stopEpoch.incrementAndGet()
                    res
                }
            } finally {
                done.complete(Unit)
            }
        }
    }

    suspend fun smartStop(context: Context = GlobalState.application): Boolean {
        val app = context.applicationContext
        ensureInitialized(app)
        val intent = lifecycle.smartRequest() ?: return false
        SmartPauseController.resetAllRetries()
        return runLock.withLock {
            if (intent != lifecycle.version || isStopBlocked) return@withLock false
            val current = sessionSnapshot
            if (current.state == SessionState.PAUSED) return@withLock true
            if (current.state != SessionState.RUNNING) return@withLock false
            VpnSessionOps.transitionSmartPauseLocked(app, current, pause = true, source = "manual")
        }
    }

    suspend fun smartResume(sessionId: Long, startedAt: Long, context: Context = GlobalState.application): Long {
        val app = context.applicationContext
        ensureInitialized(app)
        if (restorePending(app.filesDir) || !sessionSnapshot.canResumeSession(sessionId, startedAt)) return 0L
        val intent = lifecycle.smartRequest() ?: return 0L
        SmartPauseController.resetAllRetries()
        return runLock.withLock {
            if (intent != lifecycle.version || isStopBlocked || restorePending(app.filesDir)) return@withLock 0L
            val current = sessionSnapshot
            if (!current.canResumeSession(sessionId, startedAt)) return@withLock 0L
            if (current.state != SessionState.PAUSED) {
                val operational = current.state == SessionState.RUNNING && activeService?.isOperational() == true
                if (intent != lifecycle.version || isStopBlocked) return@withLock 0L
                if (current.state == SessionState.RUNNING && !operational) {
                    BetaDiagnostics.signal("session_not_operational")
                    VpnSessionOps.rollbackStart(app, ServiceErrorCode.SERVICE_DISCONNECTED, "RUNNING session is not operational")
                }
                return@withLock current.takeIf { operational }?.startedAt ?: 0L
            }
            if (options == null || activeService == null) return@withLock 0L
            if (VpnSessionOps.resumePausedSessionLocked(app, current, PausedResumeSource.USER)) current.startedAt else 0L
        }
    }

    internal suspend fun reconfigurePhysical(
        context: Context,
        next: VpnOptions,
        intent: Long,
        owner: LifecycleAccess.Generation,
    ): String = VpnSessionOps.reconfigurePhysical(context, next, intent, owner)

    internal suspend fun reconcileSmartPause(context: Context, reason: String) =
        VpnSessionOps.reconcileSmartPause(context, reason)

    internal suspend fun isolateUnconfirmedRuntime(context: Context, receipt: SettingsFence) =
        VpnSessionOps.isolateUnconfirmedRuntime(context, receipt)
}
