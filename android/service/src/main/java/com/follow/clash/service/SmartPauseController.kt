package com.follow.clash.service

import android.content.Context
import android.provider.Settings
import com.follow.clash.common.BetaDiagnostics
import com.follow.clash.common.GlobalState
import com.follow.clash.common.Phase4Mark
import com.follow.clash.service.models.SessionSnapshot
import com.follow.clash.service.models.SessionState
import com.follow.clash.service.modules.PhysicalNetworkSnapshot
import com.follow.clash.service.modules.PhysicalNetworkUpdateReason
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong

/** Process-scoped owner of Smart Pause policy, preferences, foreground observer, and manual resume state. */
object SmartPauseController {
    private const val SMART_PAUSE_PREFERENCES = "smart_pause_control"
    private const val KEY_ENABLED = "enabled"
    private const val KEY_NETWORKS = "trusted_networks"
    private const val KEY_APPLICATIONS = "trigger_applications"
    private const val KEY_CLOSE_CONNECTIONS = "close_connections"
    private val RETRY_DELAYS = longArrayOf(500L, 1_500L, 3_000L)

    private val initialized = AtomicBoolean(false)
    @Volatile var config = SmartPauseConfig()
        private set

    private val policy = SmartPausePolicy()
    private var previousPolicyConfig: SmartPauseConfig? = null
    private var previousDesiredState: SmartPauseDesiredState? = null
    @Volatile internal var savedManualResume: ManualResumeBinding? = null
    private var latestApplicationMatched = false
    private var applicationRetentionStartedAt = 0L
    @Volatile private var handoverStarting: SessionSnapshot? = null

    private var foregroundAppObserver: ForegroundAppObserver? = null
    private var policyExecutor: ConflatedPolicyExecutor<String>? = null
    private val retryEpoch = AtomicLong(0L)
    private val unknownRetrySchedule = BoundedRetrySchedule(RETRY_DELAYS)
    private val transitionRetrySchedule = BoundedRetrySchedule(RETRY_DELAYS)
    private var unknownRetryJob: Job? = null
    private var transitionRetryJob: Job? = null

    private val physicalListener: (PhysicalNetworkSnapshot) -> Unit = { onPhysicalNetworkSnapshot(it) }

    val manualOverride: Boolean get() = policy.manualOverride

    private fun bootCount(context: Context): Int = runCatching {
        Settings.Global.getInt(context.contentResolver, "boot_count", -1)
    }.getOrDefault(-1)

    fun ensureInitialized(context: Context = GlobalState.application) {
        val app = context.applicationContext
        if (!initialized.compareAndSet(false, true)) return
        val prefs = app.getSharedPreferences(SMART_PAUSE_PREFERENCES, Context.MODE_PRIVATE)
        config = SmartPauseConfig(
            enabled = prefs.getBoolean(KEY_ENABLED, false),
            trustedNetworks = prefs.getStringSet(KEY_NETWORKS, emptySet()).orEmpty().toList(),
            closeConnections = prefs.getBoolean(KEY_CLOSE_CONNECTIONS, true),
            triggerApplications = prefs.getStringSet(KEY_APPLICATIONS, emptySet()).orEmpty().toList(),
        )
        policyExecutor = ConflatedPolicyExecutor(
            scope = GlobalState,
            evaluate = { reason -> VpnController.reconcileSmartPause(app, reason) },
            onError = { GlobalState.log("Smart Pause policy evaluator failed: ${it.message}") },
        )
        foregroundAppObserver = ForegroundAppObserver(app, GlobalState) {
            invalidateTransitionRetry()
            requestEvaluation("foreground_application")
        }
        NetworkObserver.ensureStarted(app)
        NetworkObserver.addPhysicalListener(physicalListener)
        requestEvaluation(PhysicalNetworkUpdateReason.SERVICE_CREATED.name)
    }

    fun getDiagnostics(): String = SmartPauseDiagnostics.toJson(
        config, policy.manualOverride, NetworkObserver.latestSnapshot,
    )

    fun updateConfig(
        enabled: Boolean,
        trustedNetworks: List<String>,
        closeConnections: Boolean,
        triggerApplications: List<String>,
        context: Context = GlobalState.application,
    ) {
        ensureInitialized(context)
        resetAllRetries()
        val networks = trustedNetworks.map(String::trim).filter(String::isNotEmpty)
        val applications = triggerApplications.map(String::trim).filter(String::isNotEmpty).distinct()
        config = SmartPauseConfig(enabled, networks, closeConnections, applications)
        context.applicationContext.getSharedPreferences(SMART_PAUSE_PREFERENCES, Context.MODE_PRIVATE).edit()
            .putBoolean(KEY_ENABLED, enabled)
            .putStringSet(KEY_NETWORKS, networks.toSet())
            .putStringSet(KEY_APPLICATIONS, applications.toSet())
            .putBoolean(KEY_CLOSE_CONNECTIONS, closeConnections)
            .apply()
        updateForegroundAppObserver()
        requestEvaluation(PhysicalNetworkUpdateReason.CONFIG_CHANGE.name)
        GlobalState.launch {
            NetworkObserver.refresh(PhysicalNetworkUpdateReason.CONFIG_CHANGE)
            requestEvaluation(PhysicalNetworkUpdateReason.CONFIG_CHANGE.name)
        }
    }

    suspend fun reevaluate(context: Context = GlobalState.application): Boolean {
        ensureInitialized(context)
        NetworkObserver.refresh(PhysicalNetworkUpdateReason.APP_FOREGROUND)
        val generation = requestEvaluation(PhysicalNetworkUpdateReason.APP_FOREGROUND.name)
        policyExecutor?.await(generation)
        return true
    }

    fun requestEvaluation(reason: String): Long = policyExecutor?.submit(reason) ?: 0L

    private fun onPhysicalNetworkSnapshot(snapshot: PhysicalNetworkSnapshot) {
        invalidateTransitionRetry()
        if (classifySmartPauseNetwork(snapshot, config.trustedNetworks) != SmartPausePhysicalNetwork.UNKNOWN) {
            synchronized(this) {
                unknownRetryJob?.cancel()
                unknownRetryJob = null
                unknownRetrySchedule.reset()
            }
        }
        Phase4Mark.emit(
            "smart_pause_network_snapshot",
            mapOf(
                "network_generation" to snapshot.generation,
                "network_type" to snapshot.transport,
                "ip_count" to snapshot.ipv4Addresses.size,
                "known" to snapshot.isKnown,
            ),
        )
        requestEvaluation(snapshot.reason.name)
    }

    internal fun beginFreshSession() {
        applicationRetentionStartedAt = System.currentTimeMillis()
        latestApplicationMatched = false
        policy.onSessionStopped()
        foregroundAppObserver?.beginSession(applicationRetentionStartedAt)
    }

    internal fun setHandoverStarting(starting: SessionSnapshot?) {
        handoverStarting = starting
        updateForegroundAppObserver()
    }

    internal fun onSessionStopped() {
        savedManualResume = null
        previousDesiredState = null
        if (policy.manualOverride) {
            policy.onSessionStopped()
            Phase4Mark.emit("smart_pause_override_changed", mapOf("manual_override" to false, "source" to "session_stopped"))
        }
    }

    internal fun updateForegroundAppObserver() {
        val snapshot = VpnController.sessionSnapshot
        foregroundAppObserver?.update(
            active = config.enabled && VpnController.options?.enable == true &&
                observesForeground(snapshot, false, handoverStarting),
            applications = config.triggerApplications,
            keepPausedOnLock = snapshot.state == SessionState.PAUSED && latestApplicationMatched,
            sessionPaused = snapshot.state == SessionState.PAUSED,
        )
    }

    internal fun prepareManualResumeWitness(
        context: Context,
        current: SessionSnapshot,
        source: PausedResumeSource,
        runtimeVersion: String?,
    ): Pair<Boolean, ManualResumeBinding?> {
        val application = if (config.enabled) foregroundAppObserver?.sample() else null
        latestApplicationMatched = application?.matched == true
        val network = NetworkObserver.latestSnapshot
        val protect = config.enabled && source == PausedResumeSource.USER &&
            (manualResumeTrusted(source, network, config) || latestApplicationMatched)
        val witnessed = if (protect) {
            captureManualResume(context, current, runtimeVersion, config, network, application?.since)
        } else null
        return protect to witnessed
    }

    internal suspend fun commitResume(protect: Boolean, transition: suspend () -> Boolean): Boolean =
        policy.commitResume(protect, transition)

    internal fun onRuntimeCommitted(
        context: Context,
        snapshot: SessionSnapshot,
        state: String,
        durableVersion: String?,
        witnessed: ManualResumeBinding?,
    ) {
        val rebound = witnessed?.rebindForVersion(
            snapshot, durableVersion, config, bootCount(context), policy.manualOverride,
        )
        val prior = witnessed?.version ?: SettingsCoordinator.activeSetupPayload?.runtimeVersion
        val changedSource = prior != null &&
            prior.substringBeforeLast(':') != durableVersion?.substringBeforeLast(':')
        if (changedSource && state == SessionState.RUNNING && policy.manualOverride) {
            Phase4Mark.emit("smart_override_transfer", mapOf("result" to (rebound != null)))
        }
        savedManualResume = rebound
        if (state == SessionState.PAUSED || (rebound == null && (witnessed != null || changedSource))) {
            policy.onSessionStopped()
        }
    }

    internal suspend fun reconcileLocked(
        context: Context,
        reason: String,
        executeAction: suspend (SmartPauseAction) -> Boolean?,
    ): Boolean? {
        if (VpnController.isStopBlocked) return null
        val network = NetworkObserver.latestSnapshot
        val current = VpnController.sessionSnapshot
        val currentConfig = config
        val previousConfig = previousPolicyConfig
        if (previousConfig != null && (previousConfig.enabled != currentConfig.enabled ||
                previousConfig.trustedNetworks.toSet() != currentConfig.trustedNetworks.toSet() ||
                previousConfig.triggerApplications.toSet() != currentConfig.triggerApplications.toSet())
        ) {
            if (policy.manualOverride) Phase4Mark.emit("smart_override_rules_changed")
            policy.onSessionStopped()
        }
        previousPolicyConfig = currentConfig
        val networkState = classifySmartPauseNetwork(network, currentConfig.trustedNetworks)
        val previousOverride = policy.manualOverride
        val policyConfig = currentConfig.copy(enabled = currentConfig.enabled && VpnController.options?.enable == true)
        val application = if (policyConfig.enabled) foregroundAppObserver?.sample() else null
        latestApplicationMatched = application?.matched == true
        val checkingLive = current.state == SessionState.RUNNING && previousOverride && savedManualResume != null
        var manualProofExpired = false
        val unknownExhausted = unknownRetrySchedule.nextDelay() == null
        if (checkingLive) {
            val proof = savedManualResume?.stamp
            val setup = SettingsCoordinator.activeSetupPayload
            val witnessed = setup?.let {
                captureManualResume(context, current, it.runtimeVersion, policyConfig, network, application?.since)
            }
            val decision = policy.recheckManualResume(
                proof, witnessed?.stamp,
                policyConfig.enabled && policyConfig.trustedNetworks.isNotEmpty() &&
                    networkState == SmartPausePhysicalNetwork.UNKNOWN && !unknownExhausted,
            )
            if (decision == ResumeContinuity.WAITING) {
                scheduleUnknownRetry()
                return null
            }
            manualProofExpired = proof?.wifi != null && decision == ResumeContinuity.UNPROVEN
            if (proof != null && decision == ResumeContinuity.UNPROVEN) {
                Phase4Mark.emit("smart_pause_override_recovery", mapOf("result" to decision.name.lowercase()))
            }
            if (policy.manualOverride && witnessed != null) {
                savedManualResume = witnessed
            }
        }
        val desired = policy.desiredState(
            policyConfig, current.state, networkState, unknownExhausted, recovering = false, latestApplicationMatched,
        )
        val action = smartPauseActionFor(current.state, desired, recovering = false)
        if (unknownRetryFallback(policyConfig, networkState, unknownExhausted, action, latestApplicationMatched, manualProofExpired)) {
            BetaDiagnostics.signal("smart_unknown_exhausted")
        }
        if (previousOverride != policy.manualOverride) {
            Phase4Mark.emit("smart_pause_override_changed", mapOf("manual_override" to policy.manualOverride, "source" to "policy"))
        }
        Phase4Mark.emit(
            "smart_pause_evaluate",
            mapOf(
                "session_state" to current.state, "session_id" to current.sessionId, "smart_paused" to current.smartPaused,
                "state_options_enable" to VpnController.options?.enable, "config_enabled" to currentConfig.enabled,
                "network_state" to networkState.name, "network_generation" to (network?.generation ?: 0L),
                "trusted" to (networkState == SmartPausePhysicalNetwork.TRUSTED_WIFI),
                "ip_count" to (network?.ipv4Addresses?.size ?: 0), "reason" to reason,
                "manual_override" to policy.manualOverride, "desired" to desired.name,
                "action" to action.name, "attempt" to (transitionRetrySchedule.executedAttempts + 1),
            ),
        )
        runCatching {
            SmartPauseDiagnostics.record(
                context, current.sessionId, reason, current.state, previousDesiredState, desired,
                networkState, network, networkState == SmartPausePhysicalNetwork.TRUSTED_WIFI, action,
            )
        }
        previousDesiredState = desired
        if (action == SmartPauseAction.RETRY) {
            scheduleUnknownRetry()
            return null
        }
        val transitionSucceeded = executeAction(action)
        when (transitionSucceeded) {
            true -> clearTransitionRetry()
            false -> scheduleTransitionRetry()
            null -> Unit
        }
        return transitionSucceeded
    }

    internal fun triggerLabel(networkState: SmartPausePhysicalNetwork): String = when {
        !latestApplicationMatched -> "wifi"
        networkState == SmartPausePhysicalNetwork.TRUSTED_WIFI -> "both"
        else -> "app"
    }

    internal fun currentNetworkState(): SmartPausePhysicalNetwork =
        classifySmartPauseNetwork(NetworkObserver.latestSnapshot, config.trustedNetworks)

    private fun captureManualResume(
        context: Context,
        snapshot: SessionSnapshot,
        version: String?,
        config: SmartPauseConfig,
        network: PhysicalNetworkSnapshot?,
        appSince: Long?,
    ): ManualResumeBinding? {
        version ?: return null
        val stamp = ManualResumeStamp.capture(snapshot, version, config, bootCount(context), network, appSince)
            ?: return null
        return ManualResumeBinding(stamp, version)
    }

    @Synchronized
    private fun scheduleUnknownRetry() {
        if (unknownRetryJob?.isActive == true) return
        val retryDelay = unknownRetrySchedule.nextDelay() ?: run {
            BetaDiagnostics.signal("smart_unknown_exhausted")
            return
        }
        Phase4Mark.emit("smart_pause_retry", mapOf("kind" to "unknown", "attempt" to (unknownRetrySchedule.executedAttempts + 1), "delay_ms" to retryDelay))
        unknownRetryJob = GlobalState.launch {
            delay(retryDelay)
            synchronized(this@SmartPauseController) { unknownRetryJob = null; unknownRetrySchedule.markExecuted() }
            NetworkObserver.refresh(PhysicalNetworkUpdateReason.UNKNOWN_RETRY)
            requestEvaluation(PhysicalNetworkUpdateReason.UNKNOWN_RETRY.name)
        }
    }

    @Synchronized
    private fun scheduleTransitionRetry() {
        if (transitionRetryJob?.isActive == true) return
        val retryDelay = transitionRetrySchedule.nextDelay() ?: run {
            BetaDiagnostics.signal("smart_retry_exhausted")
            return
        }
        val epoch = retryEpoch.get()
        Phase4Mark.emit("smart_pause_retry", mapOf("kind" to "transition", "attempt" to (transitionRetrySchedule.executedAttempts + 1), "delay_ms" to retryDelay))
        transitionRetryJob = GlobalState.launch {
            delay(retryDelay)
            synchronized(this@SmartPauseController) {
                transitionRetryJob = null
                if (retryEpoch.get() != epoch) return@launch
                transitionRetrySchedule.markExecuted()
            }
            requestEvaluation("transition_retry")
        }
    }

    @Synchronized
    private fun invalidateTransitionRetry() {
        retryEpoch.incrementAndGet()
        clearTransitionRetry()
    }

    @Synchronized
    private fun clearTransitionRetry() {
        transitionRetryJob?.cancel()
        transitionRetryJob = null
        transitionRetrySchedule.reset()
    }

    @Synchronized
    fun resetAllRetries() {
        retryEpoch.incrementAndGet()
        clearTransitionRetry()
        unknownRetryJob?.cancel()
        unknownRetryJob = null
        unknownRetrySchedule.reset()
    }
}
