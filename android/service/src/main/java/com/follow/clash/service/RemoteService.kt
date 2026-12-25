package com.follow.clash.service

import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.IBinder
import android.os.SystemClock
import com.google.gson.JsonObject
import com.google.gson.Gson
import com.google.gson.JsonParser
import java.io.File
import com.follow.clash.common.BroadcastAction
import com.follow.clash.common.GlobalState
import com.follow.clash.common.Phase4Mark
import com.follow.clash.common.BetaDiagnostics
import com.follow.clash.common.ServiceDelegate
import com.follow.clash.common.TaskRemovalStopStore
import com.follow.clash.common.chunkedForAidl
import com.follow.clash.common.intent
import com.follow.clash.common.sendBroadcast
import com.follow.clash.core.Core
import com.follow.clash.service.State.delegate
import com.follow.clash.service.State.intent
import com.follow.clash.service.State.runLock
import com.follow.clash.service.State.lifecycle
import com.follow.clash.service.models.NotificationParams
import com.follow.clash.service.models.SessionSnapshot
import com.follow.clash.service.models.SessionState
import com.follow.clash.service.models.SessionTransitions
import com.follow.clash.service.models.canResumeSession
import com.follow.clash.service.models.ServiceErrorCode
import com.follow.clash.service.models.ServiceOperationResult
import com.follow.clash.service.models.VpnOptions
import com.follow.clash.service.models.getIpv4RouteAddress
import com.follow.clash.service.models.getIpv6RouteAddress
import com.follow.clash.service.modules.NetworkObserveModule
import com.follow.clash.service.modules.NetworkConnectionRecoveryPolicy
import com.follow.clash.service.modules.PhysicalNetworkSnapshot
import com.follow.clash.service.modules.PhysicalNetworkUpdateReason
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.delay
import kotlinx.coroutines.Job
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.withContext
import kotlin.coroutines.suspendCoroutine
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeoutOrNull
import java.util.UUID
import java.util.concurrent.atomic.AtomicLong
import kotlin.coroutines.resume

internal fun quickSetupOperationResult(message: String?): ServiceOperationResult = when {
    message == null -> ServiceOperationResult.failure(
        ServiceErrorCode.INTERNAL_ERROR,
        "Core quick setup returned no result",
    )
    message.isEmpty() -> ServiceOperationResult.success()
    message == "init failed" -> ServiceOperationResult.failure(
        ServiceErrorCode.CORE_INIT_FAILED,
        message,
    )
    else -> ServiceOperationResult.failure(
        ServiceErrorCode.CONFIG_LOAD_FAILED,
        message,
    )
}

internal fun canReuseRunningSession(state: String, operational: Boolean): Boolean =
    state == SessionState.RUNNING && operational

internal fun VpnRecoveryCheckpoint.forObserverReattach(snapshot: SessionSnapshot): VpnRecoveryCheckpoint? {
    if (state != snapshot.state || sessionId != snapshot.sessionId || startedAt != snapshot.startedAt) return null
    return when (state) {
        SessionState.RUNNING -> copy(applicationPauseActive = false)
        SessionState.PAUSED -> copy(manualResume = null)
        else -> null
    }
}

internal fun disconnectedSessionSnapshot(message: String): SessionSnapshot =
    SessionSnapshot.stopped(ServiceErrorCode.SERVICE_DISCONNECTED, message)

// A failed attempt is reported by the loop before it knows whether to retry.
// Only its owner may report a terminal failure, before revoking its own grant.
internal fun RecoveryClaim.reportTerminalFailure(
    snapshot: SessionSnapshot,
    ownsIntent: () -> Boolean,
    emit: () -> Unit = { Phase4Mark.emit("vpn_recovery_terminal_failed") },
) {
    runCatching { if (starting === snapshot && ownsIntent()) emit() }
}

internal data class CleanupResolution(
    val snapshot: SessionSnapshot,
    val clearDelegate: Boolean,
)

internal fun cleanupResolution(
    current: SessionSnapshot,
    result: ServiceOperationResult,
): CleanupResolution = if (result.success) {
    CleanupResolution(
        snapshot = SessionSnapshot.stopped(),
        clearDelegate = true,
    )
} else {
    CleanupResolution(
        snapshot = current.copy(
            state = SessionState.STOPPING,
            lastErrorCode = result.errorCode,
            lastErrorMessage = result.message,
        ),
        clearDelegate = false,
    )
}

internal fun isCurrentDelegateGeneration(callbackGeneration: Long, currentGeneration: Long): Boolean =
    callbackGeneration == currentGeneration

class RemoteService : Service(), CoroutineScope {
    private val serviceJob = SupervisorJob()
    override val coroutineContext = serviceJob + Dispatchers.Default
    private val sessionCounter = AtomicLong(System.currentTimeMillis())
    private val delegateGeneration get() = State.delegateGeneration
    private val disconnected: (Long, String) -> Unit = ::handleServiceDisconnected
    private val finishVpnRevocation: (SessionSnapshot) -> Unit = { stopped ->
        disableRecovery()
        if (stopped.state == SessionState.STOPPED) clearDelegate()
        applySession(stopped)
        if (stopped.state == SessionState.STOPPING) resumeCleanupLocked()
    }
    private val smartPausePolicy = SmartPausePolicy()
    private val bootCount by lazy {
        runCatching {
            android.provider.Settings.Global.getInt(contentResolver, "boot_count", -1)
        }.getOrDefault(-1)
    }
    private var savedManualResume: ManualResumeBinding? = null
    @Volatile private var smartPauseConfig = SmartPauseConfig()
    @Volatile private var latestPhysicalNetwork: PhysicalNetworkSnapshot? = null
    private val foregroundAppObserver by lazy {
        ForegroundAppObserver(this, this) {
            invalidateTransitionRetry()
            requestSmartPauseEvaluation("foreground_application")
        }
    }
    private lateinit var policyExecutor: ConflatedPolicyExecutor<String>
    private val retryEpoch = AtomicLong(0L)
    private val unknownRetrySchedule = BoundedRetrySchedule(RETRY_DELAYS)
    private val transitionRetrySchedule = BoundedRetrySchedule(RETRY_DELAYS)
    private var unknownRetryJob: Job? = null
    private var transitionRetryJob: Job? = null
    private val networkConnectionRecovery = NetworkConnectionRecoveryPolicy()
    private val networkObserveModule by lazy { NetworkObserveModule(this) }
    private var networkObserverJob: Job? = null
    private var previousDesiredState: SmartPauseDesiredState? = null
    private var previousPolicyConfig: SmartPauseConfig? = null
    private var latestApplicationMatched = false
    private var applicationRetentionStartedAt = 0L
    private var pendingRecovery: VpnRecoveryCheckpoint? = null
    @Volatile private var handoverStarting: SessionSnapshot? = null
    private var recoveryWaiter: CheckpointRecoveryLoop? = null
    private val recoveryStore by lazy { VpnRecoveryStore(this) }
    @Volatile private var activeSetupPayload: QuickSetupPayload? = null
    @Volatile private var forceNonSticky = false
    @Volatile private var recoveryJob: Job? = null
    private var recoveryWatchdogJob: Job? = null
    @Volatile private var recoveryGeneration = 0L
    private val queuedRecovery = QueuedRecovery()

    private fun restoring() = restorePending(filesDir)

    private fun exposedSnapshot(): SessionSnapshot = synchronized(lifecycle) {
        queuedRecovery.expose(State.snapshot)
    }

    override fun onCreate() {
        super.onCreate()
        policyExecutor = ConflatedPolicyExecutor(
            scope = this,
            evaluate = ::reconcileSmartPauseState,
            onError = { GlobalState.log("Smart Pause policy evaluator failed: ${it.message}") },
        )
        val interrupted = synchronized(lifecycle) {
            State.settingsInstance = settingsInstance
            State.recoveryClaim?.takeIf { it.interrupted(State.snapshot) }
        }
        State.onVpnRevoked = finishVpnRevocation
        State.onDelegateDisconnected = disconnected
        launch {
            runLock.withLock {
                if (settingsGate.claimColdCleanup() && android.os.Build.VERSION.SDK_INT >= 26 &&
                    State.snapshot.state == SessionState.STOPPED && !restoring()
                ) {
                    val checkpoint = recoveryStore.peekValid()
                    if (checkpoint == null || checkpoint.setup.runtimeVersion != null) {
                        runCatching {
                            retireProviderCaches(
                                filesDir.canonicalFile, File(noBackupFilesDir, "runtime-versions").canonicalFile,
                                checkpoint?.setup?.runtimeVersion,
                            )
                        }
                    }
                }
                val binding = delegate?.serviceState?.value
                if (binding != null && binding.first == null) {
                    // A disconnect can arrive between service incarnations.
                    handleServiceDisconnected(delegateGeneration, binding.second)
                } else resumeCleanupLocked()
            }
        }
        recoveryStore.readValid()?.let { checkpoint ->
            if (TaskRemovalExitGuard.applyIfNeeded(this, checkpoint)) {
                forceNonSticky = true
            }
        }
        val preferences = getSharedPreferences(SMART_PAUSE_PREFERENCES, Context.MODE_PRIVATE)
        smartPauseConfig = SmartPauseConfig(
            enabled = preferences.getBoolean(KEY_ENABLED, false),
            trustedNetworks = preferences.getStringSet(KEY_NETWORKS, emptySet()).orEmpty().toList(),
            closeConnections = preferences.getBoolean(KEY_CLOSE_CONNECTIONS, true),
            triggerApplications = preferences.getStringSet(KEY_APPLICATIONS, emptySet()).orEmpty().toList(),
        )
        // The physical service can outlive this Binder service in one process.
        val attached = State.snapshot
        if (attached.state == SessionState.RUNNING || attached.state == SessionState.PAUSED) {
            recoveryStore.peekValid()?.forObserverReattach(attached)?.let {
                // Enabling the observer can publish its first sample immediately.
                activeSetupPayload = it.setup
                savedManualResume = it.resumeBinding()
                applicationRetentionStartedAt = it.applicationRetentionStartedAt
                foregroundAppObserver.beginSession(applicationRetentionStartedAt)
                updateForegroundAppObserver(it)
            }
        }
        networkObserveModule.controlPlane.attach(::onPhysicalNetworkSnapshot)
        networkObserverJob = launch {
            runCatching { networkObserveModule.install() }
                .onSuccess {
                    networkObserveModule.setCoreDnsUpdatesEnabled(
                        State.snapshot.state != SessionState.STOPPED,
                    )
                }
                .onFailure {
                    GlobalState.log("Physical network observer failed to install: ${it.message}")
                }
            requestSmartPauseEvaluation(PhysicalNetworkUpdateReason.SERVICE_CREATED.name)
        }
        requestSmartPauseEvaluation(PhysicalNetworkUpdateReason.SERVICE_CREATED.name)
        if (interrupted != null && !restoring()) {
            synchronized(lifecycle) {
                val recovery = RecoveryOwner(interrupted.checkpoint)
                recoveryJob = launch { recoverFromCheckpoint(recovery, interrupted) }
            }
        }
    }

    private fun onPhysicalNetworkSnapshot(snapshot: PhysicalNetworkSnapshot) {
        latestPhysicalNetwork = snapshot
        invalidateTransitionRetry()
        if (classifySmartPauseNetwork(snapshot, smartPauseConfig.trustedNetworks) !=
            SmartPausePhysicalNetwork.UNKNOWN
        ) {
            unknownRetryJob?.cancel()
            unknownRetryJob = null
            unknownRetrySchedule.reset()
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
        requestSmartPauseEvaluation(snapshot.reason.name)
    }

    private fun requestSmartPauseEvaluation(reason: String): Long = policyExecutor.submit(reason)

    private suspend fun reconcileSmartPauseState(reason: String) {
        runLock.withLock {
            val waiter = recoveryWaiter
            if (waiter != null) waiter.wake()
            else if (!restoring()) reconcileSmartPauseStateLocked(reason)
        }
    }

    private suspend fun reconcileSmartPauseStateLocked(
        reason: String,
        recovery: RecoveryOwner? = null,
        unknownExhausted: Boolean = unknownRetrySchedule.nextDelay() == null,
    ): Boolean? {
        if (VpnRecoveryStore.access.current.blocked) return null
        // Read physical truth only after acquiring runLock. A snapshot captured
        // while waiting for this lifecycle gate is historical, not authority.
        val network = latestPhysicalNetwork
        val current = State.snapshot
        val config = smartPauseConfig
        val previousConfig = previousPolicyConfig
        if (previousConfig != null && (previousConfig.enabled != config.enabled ||
                previousConfig.trustedNetworks.toSet() != config.trustedNetworks.toSet() ||
                previousConfig.triggerApplications.toSet() != config.triggerApplications.toSet())) {
            if (smartPausePolicy.manualOverride) Phase4Mark.emit("smart_override_rules_changed")
            smartPausePolicy.onSessionStopped()
        }
        previousPolicyConfig = config
        val recovering = recovery != null
        val networkState = classifySmartPauseNetwork(network, config.trustedNetworks)
        val previousOverride = smartPausePolicy.manualOverride
        val policyConfig = config.copy(
            enabled = config.enabled && State.options?.enable == true,
        )
        val application = if (policyConfig.enabled) foregroundAppObserver.sample() else null
        latestApplicationMatched = application?.matched == true
        val restoring = recovering || (savedManualResume?.awaitingCheck == true && current.state == SessionState.RUNNING)
        val checkingLive = current.state == SessionState.RUNNING && previousOverride && savedManualResume != null
        var witnessed: ManualResumeBinding? = null
        var manualProofExpired = false
        if (restoring || checkingLive) {
            val proof = if (recovering) recovery?.checkpoint?.manualResume else savedManualResume?.stamp
            val setup = recovery?.checkpoint?.setup ?: activeSetupPayload ?: recoveryStore.peekValid()?.setup
            witnessed = setup?.let { captureManualResume(current, it.runtimeVersion, policyConfig, network, application?.since) }
            val decision = smartPausePolicy.recheckManualResume(
                proof, witnessed?.stamp,
                policyConfig.enabled && policyConfig.trustedNetworks.isNotEmpty() &&
                    networkState == SmartPausePhysicalNetwork.UNKNOWN && !unknownExhausted,
            )
            if (decision == ResumeContinuity.WAITING) {
                if (!recovering) scheduleUnknownRetry()
                return null
            }
            if (restoring && !recovering) savedManualResume = savedManualResume?.copy(awaitingCheck = false)
            manualProofExpired = proof?.wifi != null && decision == ResumeContinuity.UNPROVEN
            if (proof != null && (restoring || decision == ResumeContinuity.UNPROVEN)) Phase4Mark.emit(
                "smart_pause_override_recovery",
                mapOf("result" to decision.name.lowercase()),
            )
        }
        val desired = smartPausePolicy.desiredState(
            config = policyConfig,
            sessionState = current.state,
            network = networkState,
            unknownExhausted = unknownExhausted,
            recovering = recovering,
            applicationMatched = latestApplicationMatched,
        )
        val action = smartPauseActionFor(current.state, desired, recovering)
        if (unknownRetryFallback(policyConfig, networkState, unknownExhausted, action,
                latestApplicationMatched, manualProofExpired)
        ) BetaDiagnostics.signal("smart_unknown_exhausted")
        if (current.state == SessionState.RUNNING && action == SmartPauseAction.NO_ACTION && savedManualResume != null) {
            updateManualResumeEvidence(current, witnessed.takeIf { smartPausePolicy.manualOverride })
        }
        if (current.state == SessionState.PAUSED && action == SmartPauseAction.NO_ACTION) {
            recoveryStore.readValid()?.takeIf { it.applicationPauseActive != latestApplicationMatched }?.let {
                recoveryStore.save(it.copy(applicationPauseActive = latestApplicationMatched,
                    updatedAt = System.currentTimeMillis()))
            }
        }
        if (previousOverride != smartPausePolicy.manualOverride) {
            Phase4Mark.emit(
                "smart_pause_override_changed",
                mapOf(
                    "manual_override" to smartPausePolicy.manualOverride,
                    "source" to "policy",
                ),
            )
        }
        Phase4Mark.emit(
            "smart_pause_evaluate",
            mapOf(
                "session_state" to current.state,
                "session_id" to current.sessionId,
                "smart_paused" to current.smartPaused,
                "state_options_enable" to State.options?.enable,
                "config_enabled" to config.enabled,
                "network_state" to networkState.name,
                "network_generation" to (network?.generation ?: 0L),
                "trusted" to (networkState == SmartPausePhysicalNetwork.TRUSTED_WIFI),
                "ip_count" to (network?.ipv4Addresses?.size ?: 0),
                "reason" to reason,
                "manual_override" to smartPausePolicy.manualOverride,
                "desired" to desired.name,
                "action" to action.name,
                "attempt" to (transitionRetrySchedule.executedAttempts + 1),
            ),
        )
        runCatching {
            SmartPauseDiagnostics.record(
                context = this,
                sessionId = current.sessionId,
                reason = reason,
                runtimeState = current.state,
                previousDesiredState = previousDesiredState,
                desiredState = desired,
                networkState = networkState,
                network = network,
                trusted = networkState == SmartPausePhysicalNetwork.TRUSTED_WIFI,
                action = action,
            )
        }
        previousDesiredState = desired
        maybeRecoverNetworkConnections(network, config, current)

        if (action == SmartPauseAction.RETRY) {
            if (!recovering) scheduleUnknownRetry()
            return null
        }
        val transitionSucceeded = when {
            recovery != null -> completePendingRecoveryLocked(action, recovery, witnessed)
            action == SmartPauseAction.PAUSE ->
                transitionSmartPauseLocked(
                    current, true, "native_policy",
                    trigger = when {
                        !latestApplicationMatched -> "wifi"
                        networkState == SmartPausePhysicalNetwork.TRUSTED_WIFI -> "both"
                        else -> "app"
                    },
                )
            action == SmartPauseAction.START ->
                resumePausedSessionLocked(current, PausedResumeSource.POLICY)
            else -> null
        }
        when (transitionSucceeded) {
            true -> clearTransitionRetry()
            false -> if (!recovering) scheduleTransitionRetry()
            null -> Unit
        }
        return transitionSucceeded
    }

    private suspend fun completePendingRecoveryLocked(
        action: SmartPauseAction,
        recovery: RecoveryOwner,
        witnessed: ManualResumeBinding?,
    ): Boolean {
        val checkpoint = recovery.checkpoint
        val starting = recovery.starting
        val next = when (action) {
            SmartPauseAction.PAUSE -> SessionTransitions.paused(starting)
            SmartPauseAction.START -> SessionTransitions.running(starting)
            else -> return false
        }
        return commitRecoveredSession(
            current = recovery::current,
            transition = {
                delegate?.useService(timeoutMillis = 10_000L) { service ->
                    if (!recovery.current()) false
                    else if (action == SmartPauseAction.PAUSE) {
                        service.smartStop() && !service.isOperational()
                    } else {
                        service.start().success && service.isOperational()
                    }
                }?.getOrNull() == true
            },
            persist = {
                persistCheckpoint(next, next.state, checkpoint.options, checkpoint.setup, witnessed = witnessed)
            },
            publish = {
                pendingRecovery = null
                recoveryWaiter = null
                applySession(next)
                runCatching { BroadcastAction.SERVICE_CREATED.sendBroadcast() }
            },
        )
    }

    @Synchronized
    private fun scheduleUnknownRetry() {
        if (unknownRetryJob?.isActive == true) return
        val retryDelay = unknownRetrySchedule.nextDelay() ?: run {
            BetaDiagnostics.signal("smart_unknown_exhausted")
            return
        }
        val attempt = unknownRetrySchedule.executedAttempts + 1
        Phase4Mark.emit("smart_pause_retry", mapOf("kind" to "unknown", "attempt" to attempt, "delay_ms" to retryDelay))
        unknownRetryJob = launch {
            delay(retryDelay)
            synchronized(this@RemoteService) {
                unknownRetryJob = null
                unknownRetrySchedule.markExecuted()
            }
            networkObserveModule.controlPlane.refresh(
                PhysicalNetworkUpdateReason.UNKNOWN_RETRY,
            )
            requestSmartPauseEvaluation(PhysicalNetworkUpdateReason.UNKNOWN_RETRY.name)
        }
    }

    @Synchronized
    private fun scheduleTransitionRetry() {
        if (transitionRetryJob?.isActive == true) return
        val retryDelay = transitionRetrySchedule.nextDelay() ?: run {
            BetaDiagnostics.signal("smart_retry_exhausted")
            return
        }
        val attempt = transitionRetrySchedule.executedAttempts + 1
        val epoch = retryEpoch.get()
        Phase4Mark.emit("smart_pause_retry", mapOf("kind" to "transition", "attempt" to attempt, "delay_ms" to retryDelay))
        transitionRetryJob = launch {
            delay(retryDelay)
            synchronized(this@RemoteService) {
                transitionRetryJob = null
                if (retryEpoch.get() != epoch) return@launch
                transitionRetrySchedule.markExecuted()
            }
            requestSmartPauseEvaluation("transition_retry")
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
    private fun resetAllPolicyRetries() {
        retryEpoch.incrementAndGet()
        clearTransitionRetry()
        unknownRetryJob?.cancel()
        unknownRetryJob = null
        unknownRetrySchedule.reset()
    }

    private suspend fun maybeRecoverNetworkConnections(
        network: PhysicalNetworkSnapshot?, config: SmartPauseConfig, session: SessionSnapshot,
    ) {
        val reason = networkConnectionRecovery.observe(
            network,
            closeConnections = config.closeConnections,
            sessionActive = session.state == SessionState.RUNNING || session.state == SessionState.PAUSED,
        ) ?: return
        Phase4Mark.emit(
            "network_handover_close_connections",
            mapOf("network_generation" to network?.generation, "network_type" to network?.transport,
                "reason" to reason.name),
        )
        // The portal can recover without changing its DNS list or Android network ID.
        // Reset resolver transports as well as tracked application connections.
        val resolverReset = coreLifecycleAction("resetConnections")
        val closed = coreLifecycleAction("closeConnections")
        GlobalState.log("Network connection recovery reason=${reason.name} resolver=$resolverReset connections=$closed")
        Phase4Mark.emit(
            "network_handover_close_connections_complete",
            mapOf("result" to closed, "resolver_reset" to resolverReset, "reason" to reason.name),
        )
    }

    private fun mayActivateRuntime(): Boolean {
        if (restoring()) return false
        val active = activeSetupPayload ?: recoveryStore.peekValid()?.setup
        return versions.mayActivate(pendingRuntime?.image, active, false)
    }

    private suspend fun transitionSmartPauseLocked(
        current: SessionSnapshot, pause: Boolean, source: String,
        trigger: String? = null,
        authorize: Boolean = false,
        witnessed: ManualResumeBinding? = null,
    ): Boolean {
        val owner = VpnRecoveryStore.access.current
        if (!lifecycle.allows(owner) || (!pause && (settingsGate.busy || !mayActivateRuntime()))) return false
        Phase4Mark.emit(
            "smart_pause_transition_requested",
            mapOf("session_state" to current.state, "action" to if (pause) "pause" else "resume", "source" to source),
        )
        val active = delegate
        if (active == null) {
            if (!pause) {
                Phase4Mark.emit(
                    "smart_pause_resume",
                    mapOf(
                        "phase" to "vpn_service_result",
                        "result" to false,
                        "tun_operational" to false,
                        "failure" to "delegate_absent",
                    ),
                )
            }
            Phase4Mark.emit(
                "smart_pause_transition_complete",
                mapOf("result" to false, "session_state" to State.snapshot.state, "source" to source),
            )
            return false
        }
        val serviceResult = active.useService { service ->
            if (!lifecycle.allows(owner)) return@useService false
            if (pause) {
                service.smartStop() && !service.isOperational()
            } else {
                Phase4Mark.emit("smart_pause_resume", mapOf("phase" to "vpn_service_begin"))
                val resumed = service.smartResume()
                val operational = resumed && service.isOperational()
                Phase4Mark.emit(
                    "smart_pause_resume",
                    mapOf(
                        "phase" to "vpn_service_result",
                        "result" to resumed,
                        "tun_operational" to operational,
                    ),
                )
                operational
            }
        }
        if (!pause && serviceResult.isFailure) {
            Phase4Mark.emit(
                "smart_pause_resume",
                mapOf(
                    "phase" to "vpn_service_result",
                    "result" to false,
                    "tun_operational" to false,
                    "failure" to "service_call_failed",
                ),
            )
        }
        if (!lifecycle.allows(owner)) return false
        var success = serviceResult.getOrNull() == true
        if (success) {
            val next = if (pause) {
                SessionTransitions.paused(current)
            } else {
                SessionTransitions.running(current)
            }
            val committed = if (pause) {
                State.options?.enable != true || persistCheckpoint(next, next.state, authorize = authorize)
            } else publishRuntime(next, State.options, authorize, witnessed = witnessed)
            if (!committed) {
                // A queued Stop owns cleanup. Never restore its TUN as compensation.
                if (!lifecycle.allows(owner)) return false
                GlobalState.log("Smart-pause transition rolled back because recovery checkpoint commit failed")
                val rolledBack = active.useService { service ->
                    if (!lifecycle.allows(owner)) return@useService false
                    if (pause) {
                        mayActivateRuntime() && service.smartResume() && service.isOperational()
                    } else {
                        service.smartStop() && !service.isOperational()
                    }
                }.getOrNull() == true
                if (!rolledBack && lifecycle.allows(owner)) {
                    clearRecoveryCheckpoint("smart_pause_checkpoint_rollback_failed")
                    stopActiveSessionLocked()
                }
                success = false
            } else {
                if (!lifecycle.allows(owner)) return false
                applySession(next)
                Phase4Mark.emit("smart_transition_cause", mapOf("source" to source, "trigger" to trigger))
            }
        }
        Phase4Mark.emit(
            "smart_pause_transition_complete",
            mapOf("result" to success, "session_state" to State.snapshot.state, "source" to source),
        )
        return success
    }

    private suspend fun resumePausedSessionLocked(
        current: SessionSnapshot,
        source: PausedResumeSource,
        authorize: Boolean = false,
    ): Boolean {
        Phase4Mark.emit(
            "smart_pause_resume",
            mapOf(
                "phase" to "begin",
                "source" to source.name.lowercase(),
                "session_state" to current.state,
                "session_id" to current.sessionId,
                "attempt" to (transitionRetrySchedule.executedAttempts + 1),
            ),
        )
        val config = smartPauseConfig
        val application = if (config.enabled) foregroundAppObserver.sample() else null
        latestApplicationMatched = application?.matched == true
        val network = latestPhysicalNetwork
        val protect = config.enabled && source == PausedResumeSource.USER &&
            (manualResumeTrusted(source, network, config) || latestApplicationMatched)
        // Never resample after the suspend point. A replacement Wi-Fi or
        // foreground visit can have arrived while the TUN was starting.
        val witnessed = if (protect) {
            val version = pendingRuntime?.image?.version ?: activeSetupPayload?.runtimeVersion
                ?: recoveryStore.peekValid()?.setup?.runtimeVersion
            captureManualResume(current, version, config, network, application?.since)
        } else null
        val success = smartPausePolicy.commitResume(protect) {
            transitionSmartPauseLocked(
                current = current,
                pause = false,
                source = source.name.lowercase(),
                authorize = authorize,
                witnessed = witnessed,
            )
        }
        if (!success) {
            Phase4Mark.emit(
                "smart_pause_resume",
                mapOf(
                    "phase" to "final",
                    "result" to false,
                    "final_state" to State.snapshot.state,
                    "session_id" to State.snapshot.sessionId,
                ),
            )
            return false
        }
        Phase4Mark.emit(
            "smart_pause_override_changed",
            mapOf(
                "manual_override" to smartPausePolicy.manualOverride,
                "source" to source.name.lowercase(),
            ),
        )
        Phase4Mark.emit(
            "smart_pause_resume",
            mapOf(
                "phase" to "final",
                "result" to true,
                "tun_operational" to true,
                "final_state" to State.snapshot.state,
                "session_id" to State.snapshot.sessionId,
                "smart_paused" to State.snapshot.smartPaused,
            ),
        )
        return true
    }

    private fun captureManualResume(
        snapshot: SessionSnapshot,
        version: String?,
        config: SmartPauseConfig,
        network: PhysicalNetworkSnapshot?,
        appSince: Long?,
    ): ManualResumeBinding? {
        version ?: return null
        val stamp = ManualResumeStamp.capture(snapshot, version, config, bootCount, network, appSince) ?: return null
        return ManualResumeBinding(stamp, version)
    }

    // A second trigger can overlap the first. Keep the latest witnessed
    // interval while running, and erase the proof once all triggers clear.
    private fun updateManualResumeEvidence(
        current: SessionSnapshot,
        next: ManualResumeBinding?,
    ) {
        if (next == savedManualResume) return
        val checkpoint = recoveryStore.peekValid() ?: return
        val setup = activeSetupPayload ?: checkpoint.setup
        if (checkpoint.state != SessionState.RUNNING || checkpoint.sessionId != current.sessionId ||
            checkpoint.startedAt != current.startedAt || checkpoint.setup != setup
        ) return
        if (recoveryStore.save(checkpoint.copy(manualResume = next?.stamp, updatedAt = System.currentTimeMillis()))) {
            savedManualResume = next
        } else {
            Phase4Mark.emit("smart_pause_override_save", mapOf("result" to false))
        }
    }

    private fun checkpointFor(
        snapshot: SessionSnapshot,
        state: String,
        options: VpnOptions,
        setup: QuickSetupPayload,
        witnessed: ManualResumeBinding?,
        recoveryFailures: Int = 0,
    ) = VpnRecoveryCheckpoint(
        installEpoch = recoveryStore.installEpoch,
        sessionId = snapshot.sessionId,
        startedAt = snapshot.startedAt,
        state = state,
        setup = setup,
        options = options,
        recoveryFailures = recoveryFailures,
        updatedAt = System.currentTimeMillis(),
        applicationPauseActive = state == SessionState.PAUSED && latestApplicationMatched,
        applicationRetentionStartedAt = applicationRetentionStartedAt,
        manualResume = witnessed?.stamp,
    )

    private fun persistCheckpoint(
        snapshot: SessionSnapshot,
        state: String,
        options: VpnOptions? = State.options,
        setup: QuickSetupPayload? = activeSetupPayload,
        authorize: Boolean = false,
        witnessed: ManualResumeBinding? = savedManualResume,
    ): Boolean {
        options ?: return false
        val resolvedSetup = setup ?: recoveryStore.peekValid()?.setup
            ?: (if (versions.managed) null else loadPersistedQuickSetupPayload(this)) ?: return false
        if (!options.enable) {
            recoveryStore.clear()
            return true
        }
        val owner = VpnRecoveryStore.access.current
        if (!lifecycle.allows(owner)) return false
        val proof = witnessed?.forCheckpoint(
            snapshot, resolvedSetup.runtimeVersion, smartPauseConfig, bootCount, smartPausePolicy.manualOverride,
        )
        val checkpoint = checkpointFor(snapshot, state, options, resolvedSetup, proof)
        val saved = recoveryStore.save(checkpoint, authorize)
        Phase4Mark.emit(
            "vpn_recovery_checkpoint",
            mapOf(
                "operation" to "save",
                "result" to saved,
                "state" to state,
                "session_id" to snapshot.sessionId,
            ),
        )
        if (!saved || !lifecycle.allows(owner)) return false

        val prior = witnessed?.version ?: activeSetupPayload?.runtimeVersion
        val changedSource = prior != null &&
            prior.substringBeforeLast(':') != resolvedSetup.runtimeVersion?.substringBeforeLast(':')
        if (changedSource && state == SessionState.RUNNING && smartPausePolicy.manualOverride) {
            Phase4Mark.emit("smart_override_transfer", mapOf("result" to (proof != null)))
        }
        savedManualResume = proof
        if (state == SessionState.PAUSED || (proof == null && (witnessed != null || changedSource))) {
            smartPausePolicy.onSessionStopped()
        }

        activeSetupPayload = resolvedSetup
        forceNonSticky = false
        startRecoveryWatchdog()
        val restartAnchorArmed = runCatching {
            // VpnService is already alive and foreground by the time a RUNNING
            // checkpoint is committed. Starting it as well as binding it gives
            // Android a foreground, sticky service record that can recreate the
            // process even when a vendor low-memory policy kills the whole UID.
            startService(VpnService::class.intent)
        }.onFailure { error ->
            GlobalState.log("Failed to arm VPN restart anchor: ${error.message}")
        }.isSuccess
        Phase4Mark.emit(
            "vpn_recovery_anchor",
            mapOf("operation" to "arm", "result" to restartAnchorArmed),
        )
        // The checkpoint is already durable. Anchor arming is a best-effort
        // reliability enhancement and must not turn a healthy VPN start into
        // an application-visible failure.
        return true
    }

    private fun startRecoveryWatchdog() {
        VpnRecoveryWatchdog.noteHealthy()
        VpnRecoveryWatchdog.arm(this)
        // Each committed checkpoint re-arms the alarm under runLock. Discard
        // any heartbeat that read an older checkpoint or timed out during this save.
        recoveryWatchdogJob?.cancel()
        recoveryWatchdogJob = launch {
            while (true) {
                delay(VpnRecoveryWatchdog.HEARTBEAT_INTERVAL_MILLIS)
                val action = if (TaskRemovalStopStore.isRequested(this@RemoteService)) {
                    WatchdogAction.CANCEL
                } else recoveryStore.watchdogAction()
                if (action == WatchdogAction.RETRY) continue
                // A cancelled heartbeat may return from disk after a restart.
                runLock.withLock {
                    if (!isActive) return@launch
                    if (action == WatchdogAction.CANCEL) {
                        VpnRecoveryWatchdog.cancel(this@RemoteService)
                        return@launch
                    }
                    VpnRecoveryWatchdog.arm(this@RemoteService)
                }
            }
        }
    }

    private fun cancelRecoveryJobs() {
        forceNonSticky = true
        invalidateQueuedRecovery()
        recoveryWatchdogJob?.cancel()
        recoveryWatchdogJob = null
    }

    private fun invalidateQueuedRecovery() = synchronized(lifecycle) {
        recoveryGeneration += 1L
        queuedRecovery.clear()
        recoveryJob?.cancel()
        recoveryJob = null
    }

    private inner class RecoveryOwner(val checkpoint: VpnRecoveryCheckpoint) {
        val generation = recoveryGeneration
        private val access = VpnRecoveryStore.access.current
        val claim = RecoveryClaim(checkpoint)
        val starting = claim.starting

        fun ownsIntent(): Boolean = State.settingsInstance == settingsInstance &&
            lifecycle.allows(access) && generation == recoveryGeneration &&
            !forceNonSticky && !TaskRemovalStopStore.isRequested(this@RemoteService)

        fun latest(): VpnRecoveryCheckpoint? = recoveryStore.readValid()?.takeIf {
            it.installEpoch == checkpoint.installEpoch && it.sessionId == checkpoint.sessionId &&
                it.startedAt == checkpoint.startedAt && it.setup == checkpoint.setup &&
                it.options == checkpoint.options
        }

        fun current() = State.snapshot === starting && ownsIntent() && latest() != null && ownsIntent()
    }

    private fun persistRecoveryFailureLocked(
        recovery: RecoveryOwner,
        nextFailures: Int,
    ): Boolean {
        val latest = recovery.latest()
        if (!recovery.ownsIntent() || State.snapshot !== recovery.starting) return false
        if (latest != null && shouldPersistRecoveryFailure(
                generation = recovery.generation,
                currentGeneration = recoveryGeneration,
                taskRemovalStopRequested = TaskRemovalStopStore.isRequested(this),
                checkpointValid = true,
                forceNonSticky = forceNonSticky,
                nextFailures = nextFailures,
            ) && recoveryStore.save(latest.withFailureCount(nextFailures, System.currentTimeMillis()))
        ) return true
        if (!recovery.ownsIntent()) return false
        // A missing or different checkpoint is not authority to erase a
        // replacement. Our own transition must still leave STARTING.
        if (latest != null) {
            recovery.claim.reportTerminalFailure(State.snapshot, recovery::ownsIntent)
            clearRecoveryCheckpoint("recovery_exhausted")
        }
        applySession(disconnectedSessionSnapshot("VPN process recovery failed"))
        return false
    }

    private fun disableRecovery() {
        cancelRecoveryJobs()
        VpnRecoveryWatchdog.cancel(this)
    }

    private fun clearRecoveryCheckpoint(reason: String): Boolean {
        disableRecovery()
        val cleared = recoveryStore.clear()
        Phase4Mark.emit(
            "vpn_recovery_checkpoint",
            mapOf("operation" to "clear", "result" to cleared, "reason" to reason),
        )
        return cleared
    }

    private fun ensurePhysicalDelegateLocked(options: VpnOptions) {
        val nextIntent = when (options.enable) {
            true -> VpnService::class.intent
            false -> CommonService::class.intent
        }
        if (intent == nextIntent && delegate != null) return
        clearDelegate()
        val generation = delegateGeneration
        delegate = ServiceDelegate(
            nextIntent,
            { message -> State.onDelegateDisconnected?.invoke(generation, message) },
        ) { binder ->
            when (binder) {
                is VpnService.LocalBinder -> binder.getService()
                is CommonService.LocalBinder -> binder.getService()
                else -> throw IllegalArgumentException("Invalid binder type")
            }
        }
        intent = nextIntent
        delegate?.bind()
    }

    private suspend fun quickSetupAwait(payload: QuickSetupPayload): ServiceOperationResult =
        withContext(NonCancellable) {
            if (settingsGate.busy) return@withContext ServiceOperationResult.failure(
                ServiceErrorCode.INTERNAL_ERROR, "Configuration update pending",
            )
            discardRuntime()
            val resolved = runCatching {
                val id = JsonParser.parseString(payload.initParamsJson).asJsonObject.get("profile-id")?.asLong
                versions.prepare(payload, id).also {
                    if (it.runtimeVersion == null && it.setupParamsJson != payload.setupParamsJson) {
                        GlobalState.log("Skipped legacy proxy choices without a confirmed configuration identity")
                    }
                }
            }.getOrElse {
                return@withContext ServiceOperationResult.failure(
                    ServiceErrorCode.INTERNAL_ERROR, "Confirmed configuration unavailable",
                )
            }
            val ticket = settingsGate.begin()
            try {
                val message = suspendCoroutine<String?> { continuation ->
                    Core.quickSetup(resolved.initParamsJson, resolved.setupWithTicket(ticket)) { response ->
                        continuation.resume(response)
                    }
                }
                val degraded = resolved.degradedReply(message, ticket)
                val operation = quickSetupOperationResult(if (degraded != null) "" else message)
                if (operation.success) {
                    activeSetupPayload = resolved
                    settingsGate.publishSelectionRuntime(degraded)
                }
                operation
            } finally {
                settingsGate.finish(ticket)
            }
        }

    private suspend fun cleanupRecoveryAttemptLocked(recovery: RecoveryOwner, message: String): Boolean {
        pendingRecovery = null
        recoveryWaiter = null
        return cleanupFailedRecoveryLocked(recovery, message)
    }

    private suspend fun beginRecoveryAttemptLocked(
        recovery: RecoveryOwner,
        loop: CheckpointRecoveryLoop,
    ): Boolean {
        if (android.net.VpnService.prepare(this) != null) {
            GlobalState.log("VPN recovery skipped because VPN ownership is unavailable")
            return false
        }
        val checkpoint = recovery.checkpoint
        val setupResult = quickSetupAwait(checkpoint.setup)
        if (!recovery.current() || !setupResult.success) return false
        State.options = checkpoint.options
        networkObserveModule.setCoreDnsUpdatesEnabled(true)
        ensurePhysicalDelegateLocked(checkpoint.options)
        if (delegate?.useService(timeoutMillis = 5_000L) { true }?.getOrNull() != true) return false

        if (!recovery.current()) return false
        pendingRecovery = checkpoint
        recoveryWaiter = loop
        applicationRetentionStartedAt = checkpoint.applicationRetentionStartedAt
        foregroundAppObserver.beginSession(applicationRetentionStartedAt)
        updateForegroundAppObserver()
        return true
    }

    private suspend fun recoverFromCheckpoint(recovery: RecoveryOwner, interrupted: RecoveryClaim? = null) {
        val initial = recovery.checkpoint
        val loop = CheckpointRecoveryLoop(
            runLock, RETRY_DELAYS, SystemClock::elapsedRealtime, interrupted = interrupted != null,
        )
        val priorFailures = runLock.withLock {
            // No attempt, cleanup, or failure-budget debit for a pending import.
            if (restoring()) return
            val latest = recovery.latest()
            if (interrupted == null) {
                if (State.snapshot.state != SessionState.STOPPED || latest == null) return
            } else if (State.recoveryClaim !== interrupted || !interrupted.interrupted(State.snapshot)) return
            if (!recovery.ownsIntent()) return
            // Keep the whole retry interval explicitly stoppable, even while
            // there is no physical delegate between attempts.
            synchronized(lifecycle) {
                if (State.settingsInstance != settingsInstance || recovery.generation != recoveryGeneration) return
                State.recoveryClaim = recovery.claim
                State.snapshot = recovery.starting
                queuedRecovery.clear(recovery.claim)
            }
            latest?.recoveryFailures ?: initial.recoveryFailures
        }
        loop.run(
            priorFailures = priorFailures,
            stepLocked = { first, exhausted ->
                when {
                    !recovery.ownsIntent() || State.snapshot !== recovery.starting -> RecoveryStep.INVALIDATED
                    !recovery.current() -> RecoveryStep.FAILED
                    first && !beginRecoveryAttemptLocked(recovery, loop) -> RecoveryStep.FAILED
                    else -> when (reconcileSmartPauseStateLocked(
                        if (first) PhysicalNetworkUpdateReason.PROCESS_RECOVERY.name
                        else PhysicalNetworkUpdateReason.UNKNOWN_RETRY.name,
                        recovery,
                        exhausted,
                    )) {
                        true -> RecoveryStep.COMMITTED
                        false -> RecoveryStep.FAILED
                        null -> RecoveryStep.WAITING
                    }
                }
            },
            retryLocked = { failures ->
                recovery.ownsIntent() && State.snapshot === recovery.starting &&
                    cleanupRecoveryAttemptLocked(recovery, "VPN recovery attempt failed") &&
                    persistRecoveryFailureLocked(recovery, failures)
            },
            refresh = { first ->
                networkObserveModule.controlPlane.refresh(
                    if (first) PhysicalNetworkUpdateReason.PROCESS_RECOVERY
                    else PhysicalNetworkUpdateReason.UNKNOWN_RETRY,
                )
            },
            report = { attempt, result ->
                Phase4Mark.emit(
                    "vpn_process_recovery",
                    mapOf(
                        "attempt" to attempt,
                        "result" to if (result == RecoveryStep.COMMITTED) "succeeded" else result.name.lowercase(),
                        "checkpoint_state" to initial.state,
                    ),
                )
            },
        )
    }

    private fun clearDelegate(owner: RecoveryAccess.Generation? = null): Boolean {
        // An accepted revoke needs the original delegate to verify and
        // finish the session. Hand it off under the same monitor.
        var previous: ServiceDelegate<IBaseService>? = null
        val detached = lifecycle.detach(owner) {
            previous = delegate
            delegate = null
            intent = null
            State.delegateGeneration += 1L
            State.cleanup.cancelLocked()
        }
        previous?.unbind()
        return detached
    }

    private suspend fun stopPhysicalLocked(timeoutMillis: Long = 10_000L): ServiceOperationResult =
        physicalStop {
            val active = delegate
            if (active != null) {
                active.useService(timeoutMillis = timeoutMillis) { it.stop() }.getOrThrow()
            } else {
                // Recovery backoff has no physical binding. Still require
                // listener acknowledgement before publishing STOPPED.
                if (setCoreListeners(false)) ServiceOperationResult.success()
                else ServiceOperationResult.failure(ServiceErrorCode.INTERNAL_ERROR, "Core listener cleanup failed")
            }
        }

    private fun resumeCleanupLocked(detached: Boolean = false) {
        val instance = if (detached) null else settingsInstance
        State.cleanup.resumeLocked(
            scope = if (detached) GlobalState else this,
            owns = { target ->
                State.settingsInstance == instance &&
                    target.owns(State.snapshot, delegateGeneration, delegate)
            },
            stop = { stopPhysicalLocked() },
            finish = { stopped ->
                clearDelegate()
                State.options = null
                if (detached) State.snapshot = stopped else applySession(stopped)
            },
        )
    }

    private fun retainCleanupLocked(failure: ServiceOperationResult, receipt: CleanupReceipt) {
        applySession(State.cleanup.resolveLocked(State.snapshot, delegateGeneration, delegate, failure, receipt))
        resumeCleanupLocked()
    }

    private suspend fun cleanupFailedRecoveryLocked(recovery: RecoveryOwner, message: String): Boolean {
        val result = stopPhysicalLocked(3_000L)
        if (!result.success) {
            recovery.claim.reportTerminalFailure(State.snapshot, recovery::ownsIntent)
            clearRecoveryCheckpoint("recovery_cleanup_failed")
            retainCleanupLocked(
                result, CleanupReceipt(SessionSnapshot.stopped(ServiceErrorCode.SERVICE_DISCONNECTED, message)),
            )
            return false
        }
        clearDelegate()
        State.options = null
        // The recovery loop still owns STARTING during backoff. Do not
        // publish STOPPED or call stopSelf until it has decided the outcome.
        updateForegroundAppObserver()
        networkObserveModule.setCoreDnsUpdatesEnabled(false)
        return true
    }

    private fun applySession(snapshot: SessionSnapshot) {
        networkObserveModule.setCoreDnsUpdatesEnabled(snapshot.state != SessionState.STOPPED)
        if (snapshot.state == SessionState.STOPPED) {
            savedManualResume = null
            discardRuntime()
            pendingRecovery = null
            recoveryWaiter = null
            previousDesiredState = null
            networkConnectionRecovery.reset()
        }
        if (snapshot.state == SessionState.STOPPED && smartPausePolicy.manualOverride) {
            smartPausePolicy.onSessionStopped()
            Phase4Mark.emit(
                "smart_pause_override_changed",
                mapOf(
                    "manual_override" to false,
                    "source" to "session_stopped",
                ),
            )
        }
        State.snapshot = snapshot
        updateForegroundAppObserver()
        if (SessionState.keepsRemoteService(snapshot.state)) {
            runCatching { startService(Intent(this, RemoteService::class.java)) }
        } else {
            stopSelf()
        }
    }
    private fun updateForegroundAppObserver(checkpoint: VpnRecoveryCheckpoint? = pendingRecovery) {
        val snapshot = State.snapshot
        val state = snapshot.state
        foregroundAppObserver.update(
            smartPauseConfig.enabled && State.options?.enable == true &&
                observesForeground(snapshot, pendingRecovery != null, handoverStarting),
            smartPauseConfig.triggerApplications,
            keepPausedOnLock = checkpoint?.let {
                it.state == SessionState.PAUSED && it.applicationPauseActive
            } == true,
            sessionPaused = state == SessionState.PAUSED,
        )
    }
    private fun replyOperation(
        callback: IOperationResultInterface,
        result: ServiceOperationResult,
    ) {
        runCatching { callback.onResult(result) }
            .onFailure { GlobalState.log("Operation result callback failed: ${it.message}") }
    }

    // Called under lifecycle only after accepting an explicit stop. A request
    // to cancel live work does not imply that VPN service ever restarted.
    private fun cancelRecoveryForStop() {
        val active = recoveryJob?.isActive == true
        cancelRecoveryJobs()
        if (active) runCatching { Phase4Mark.emit("vpn_recovery_cancelled_by_stop") }
    }

    private fun handleStopService(result: IOperationResultInterface, expected: Long? = null) {
        if (expected == 0L) {
            dispatchDormantStop(
                lifecycle, GlobalState, runLock, recoveryStore,
                ownsService = { State.settingsInstance == settingsInstance },
                snapshot = { State.snapshot },
                publish = { State.snapshot = it },
                cancelRecovery = ::cancelRecoveryForStop,
                begin = { owner ->
                    VpnRecoveryWatchdog.cancel(this@RemoteService)
                    recoveryStore.beginRevocation("explicit_stop", 0L, owner)
                },
                reply = { replyOperation(result, it) },
            )
            return
        }
        val request = synchronized(lifecycle) {
            if (State.settingsInstance != settingsInstance ||
                !matchesStopRequest(expected, exposedSnapshot().sessionId)) return@synchronized null
            val stop = lifecycle.stopping() to recoveryStore.beginRevocation(
                "explicit_stop", expected ?: State.snapshot.sessionId,
            )
            // Fence in-memory cancellation with ownership. No alarm IPC or
            // retry monitor while holding the lifecycle monitor.
            cancelRecoveryForStop()
            stop
        }
        if (request == null) {
            replyOperation(result, ServiceOperationResult.failure(ServiceErrorCode.INTERNAL_ERROR, "Stale stop"))
            return
        }
        val (done, revocation) = request
        Phase4Mark.emit(
            "vpn_service_dispatch",
            mapOf("action" to "stop", "state" to State.snapshot.state),
        )
        GlobalState.launch {
            val stopResult = try {
                runLock.withLock {
                    if (!revocation.isCurrent ||
                        (State.snapshot.state != SessionState.STOPPED &&
                            !matchesStopRequest(expected, State.snapshot.sessionId))) {
                        return@withLock ServiceOperationResult.failure(
                            ServiceErrorCode.INTERNAL_ERROR, "Superseded stop",
                        )
                    }
                    resetAllPolicyRetries()
                    disableRecovery()
                    stopActiveSessionLocked(revocation, expected)
                }
            } finally {
                done.complete(Unit)
            }
            replyOperation(result, stopResult)
        }
    }

    private suspend fun stopActiveSessionLocked(
        revocation: RecoveryRevocation? = null,
        expected: Long? = null,
    ): ServiceOperationResult {
        val current = State.snapshot
        val alreadyStopped = current.state == SessionState.STOPPED
        State.cleanup.cancelLocked()
        if (!alreadyStopped) applySession(SessionTransitions.stopping(current))
        val stopResult = stopPhysicalLocked()
        val receipt = CleanupReceipt()
        receipt.confirmed = revocation?.finishLocked {
            receipt.confirmed = true
            if (State.snapshot.lastErrorCode == ServiceErrorCode.RECOVERY_REVOCATION_PENDING) {
                State.snapshot = SessionSnapshot.stopped()
            }
        } ?: true
        if (!stopResult.success) {
            // A queued recovery can be cancelled before it publishes
            // STARTING. Keep its id addressable if listener cleanup fails.
            if (alreadyStopped) State.snapshot = current.copy(
                sessionId = expected ?: sessionCounter.incrementAndGet(),
                state = SessionState.STOPPING,
            )
            retainCleanupLocked(stopResult, receipt)
            return stopResult
        }
        coreLifecycleAction("resetTraffic")
        if (!alreadyStopped) coreLifecycleAction("forceGc")
        clearDelegate()
        State.options = null
        applySession(receipt.snapshot())
        return stopResult.withRevocation(receipt.confirmed)
    }

    private fun requestTaskRemovalStop() {
        lifecycle.invalidate()
        resetAllPolicyRetries()
        TaskRemovalStopStore.mark(this)
        // These commits are synchronous so a vendor task cleaner cannot race
        // process death against durable user intent.
        clearRecoveryCheckpoint("task_removed")
        Phase4Mark.emit(
            "vpn_task_removed",
            mapOf("phase" to "stop_requested", "state" to State.snapshot.state),
        )
        launch {
            runLock.withLock {
                clearRecoveryCheckpoint("task_removed_commit")
                val result = stopActiveSessionLocked()
                Phase4Mark.emit(
                    "vpn_task_removed",
                    mapOf("phase" to "stop_complete", "success" to result.success),
                )
            }
        }
    }

    private fun handleServiceDisconnected(generation: Long, message: String) {
        Phase4Mark.emit(
            "vpn_remote_disconnected",
            mapOf("service" to "background", "state" to State.snapshot.state, "message" to message),
        )
        GlobalState.log("Background service disconnected: $message")
        launch {
            runLock.withLock {
                // A disconnect from a service discarded during handover must
                // not overwrite the replacement session that is now RUNNING.
                if (State.settingsInstance != settingsInstance ||
                    !isCurrentDelegateGeneration(generation, delegateGeneration)) return@withLock
                if (State.snapshot.state == SessionState.RUNNING || State.snapshot.state == SessionState.PAUSED) {
                    BetaDiagnostics.signal("session_service_lost")
                }
                clearRecoveryCheckpoint("physical_service_disconnected")
                val receipt = State.cleanup.receiptLocked() ?: CleanupReceipt(disconnectedSessionSnapshot(message))
                clearDelegate()
                // The binding is gone. Only listener cleanup may still need
                // retries, and its ticket must not retain the dead delegate.
                val listeners = stopPhysicalLocked()
                if (!listeners.success) retainCleanupLocked(listeners, receipt)
                else applySession(receipt.snapshot())
            }
        }
    }

    private fun handleStartService(
        options: VpnOptions,
        runTime: Long,
        result: IOperationResultInterface,
    ) {
        if (restoring()) {
            replyOperation(result, ServiceOperationResult.failure(
                ServiceErrorCode.INTERNAL_ERROR, "Backup restore pending",
            ))
            return
        }
        val start = lifecycle.start()
        if (TaskRemovalStopStore.isRequested(this)) {
            replyOperation(
                result,
                ServiceOperationResult.failure(
                    ServiceErrorCode.INTERNAL_ERROR,
                    "VPN start is suppressed after the app task was removed",
                ),
            )
            return
        }
        resetAllPolicyRetries()
        Phase4Mark.emit(
            "vpn_service_dispatch",
            mapOf("action" to "start", "state" to State.snapshot.state, "run_time" to runTime),
        )
        launch {
            start.previousStop?.await()
            runLock.withLock {
                if (restoring() || State.snapshot.state == SessionState.STOPPING ||
                    settingsGate.busy || !lifecycle.accept(start)
                ) {
                    replyOperation(result, ServiceOperationResult.failure(ServiceErrorCode.INTERNAL_ERROR, "Superseded start"))
                    return@withLock
                }
                var current = State.snapshot
                if (current.state == SessionState.STOPPED && versions.managed) {
                    val receipt = pendingRuntime?.receipt ?: preparedStart
                    // Start itself accounts for exactly one intent transition.
                    val prior = settingsGate.read(current, settingsInstance, start.version - 1)
                    if (State.settingsInstance != settingsInstance || receipt == null || receipt != prior) {
                        if (State.settingsInstance == settingsInstance) BetaDiagnostics.signal("start_configuration_rejected")
                        replyOperation(result, ServiceOperationResult.failure(
                            ServiceErrorCode.INTERNAL_ERROR, "Configuration setup expired",
                        ))
                        return@withLock
                    }
                }
                if (!mayActivateRuntime()) {
                    BetaDiagnostics.signal("start_configuration_rejected")
                    replyOperation(result, ServiceOperationResult.failure(
                        ServiceErrorCode.INTERNAL_ERROR, "Configuration was replaced",
                    ))
                    return@withLock
                }
                if (current.state == SessionState.RUNNING) {
                    val operational = delegate?.useService { service ->
                        service.isOperational()
                    }?.getOrNull() == true
                    if (canReuseRunningSession(current.state, operational)) {
                        State.options = options
                        if (options.enable && !persistCheckpoint(current, SessionState.RUNNING, options, authorize = true)) {
                            replyOperation(
                                result,
                                ServiceOperationResult.failure(
                                    ServiceErrorCode.INTERNAL_ERROR,
                                    "VPN recovery checkpoint update failed",
                                ),
                            )
                            return@withLock
                        }
                        applySession(current)
                        replyOperation(result, ServiceOperationResult.success(current.startedAt))
                        return@withLock
                    }

                    // A different VPN app can revoke our TUN while the remote
                    // process and its RUNNING snapshot remain alive. Discard
                    // that stale session so this explicit Start establishes a
                    // new interface and reclaims Android VPN ownership.
                    BetaDiagnostics.signal("session_not_operational")
                    GlobalState.log("Discard stale RUNNING session without an operational service")
                    val stopped = stopPhysicalLocked()
                    if (!stopped.success) {
                        clearRecoveryCheckpoint("stale_session_cleanup_failed")
                        retainCleanupLocked(stopped, CleanupReceipt())
                        replyOperation(result, stopped)
                        return@withLock
                    }
                    clearDelegate()
                    applySession(SessionSnapshot.stopped())
                    current = State.snapshot
                }
                if (current.state == SessionState.PAUSED) {
                    State.options = options
                    val resumed = resumePausedSessionLocked(current, PausedResumeSource.USER, authorize = true)
                    if (resumed) {
                        replyOperation(result, ServiceOperationResult.success(current.startedAt))
                    } else {
                        replyOperation(
                            result,
                            ServiceOperationResult.failure(
                                ServiceErrorCode.TUN_START_FAILED,
                                "Paused session failed to resume",
                            ),
                        )
                    }
                    return@withLock
                }
                if (current.state != SessionState.STOPPED) {
                    replyOperation(
                        result,
                        ServiceOperationResult.failure(
                            ServiceErrorCode.INTERNAL_ERROR,
                            "Session is busy: ${current.state}",
                        ),
                    )
                    return@withLock
                }
                clearRecoveryCheckpoint("explicit_start_reset")
                val sessionId = sessionCounter.incrementAndGet()
                val startedAt = runTime.takeIf { it > 0L } ?: System.currentTimeMillis()
                State.options = options
                applySession(SessionTransitions.starting(sessionId, startedAt))
                try {
                    ensurePhysicalDelegateLocked(options)

                    var startResult: ServiceOperationResult? = null
                    delegate?.useService { service ->
                        startResult = service.start()
                    }

                    val serviceResult = startResult ?: ServiceOperationResult.failure(
                        ServiceErrorCode.SERVICE_DISCONNECTED,
                        "Background service is unavailable",
                    )
                    if (!serviceResult.success) {
                        GlobalState.log("Start service failed: ${serviceResult.errorCode} ${serviceResult.message}")
                        val failed = pendingRuntime
                        rollbackStart(serviceResult.errorCode, serviceResult.message)
                        val stopped = currentSettings()
                        if (failed != null && stopped != null &&
                            serviceResult.errorCode == ServiceErrorCode.PROXY_LISTENER_START_FAILED) {
                            val confirmed = runCatching {
                                versions.latest(failed.image.profileId, failed.image.owner)
                            }.getOrNull()
                            if (confirmed != null && permitsListenerRetry(
                                    failed, stopped, serviceResult.errorCode,
                                    cleanupConfirmed = delegate == null && State.snapshot.lastErrorCode == serviceResult.errorCode,
                                    stillOwned = lifecycle.version == start.version &&
                                        !VpnRecoveryStore.access.current.blocked && !TaskRemovalStopStore.isRequested(this@RemoteService),
                                    confirmed = confirmed,
                                )) {
                                listenerFailure = stopped
                                rejectedRuntime = stopped to failed.image
                            }
                        }
                        replyOperation(result, serviceResult)
                        return@withLock
                    }

                    val running = SessionTransitions.running(State.snapshot)
                    // Explicit STOPPED -> RUNNING creates a fresh application window.
                    // Automatic recovery restores this boundary from its checkpoint.
                    applicationRetentionStartedAt = System.currentTimeMillis()
                    latestApplicationMatched = false
                    smartPausePolicy.onSessionStopped()
                    foregroundAppObserver.beginSession(applicationRetentionStartedAt)
                    if (!publishRuntime(running, options, true, intent = start.version)) {
                        rollbackStart(
                            ServiceErrorCode.INTERNAL_ERROR,
                            "VPN recovery checkpoint commit failed",
                        )
                        replyOperation(
                            result,
                            ServiceOperationResult.failure(
                                ServiceErrorCode.INTERNAL_ERROR,
                                "VPN recovery checkpoint commit failed",
                            ),
                        )
                        return@withLock
                    }
                    applySession(running)
                    requestSmartPauseEvaluation("session_started")
                    replyOperation(result, ServiceOperationResult.success(startedAt))
                } catch (e: Exception) {
                    GlobalState.log("Start service internal error: ${e.message}")
                    rollbackStart(ServiceErrorCode.INTERNAL_ERROR, e.message)
                    replyOperation(
                        result,
                        ServiceOperationResult.failure(
                            ServiceErrorCode.INTERNAL_ERROR,
                            e.message,
                        ),
                    )
                }
            }
        }
    }

    private suspend fun rollbackStart(errorCode: String?, message: String?) {
        val cleanupResult = stopPhysicalLocked()
        val stopped = SessionSnapshot.stopped(errorCode, message)
        if (!cleanupResult.success) {
            clearRecoveryCheckpoint("rollback_cleanup_failed")
            retainCleanupLocked(
                ServiceOperationResult.failure(
                    errorCode ?: cleanupResult.errorCode ?: ServiceErrorCode.INTERNAL_ERROR,
                    message ?: cleanupResult.message,
                ),
                CleanupReceipt(stopped),
            )
            return
        }
        clearDelegate()
        State.options = null
        applySession(stopped)
    }

    private val settingsInstance = UUID.randomUUID().toString()
    private val settingsGate get() = State.settingsGate

    private fun currentSettings(): SettingsFence? {
        if (State.settingsInstance != settingsInstance) return null
        return settingsGate.read(State.snapshot, settingsInstance, lifecycle.version)
    }

    private fun replySettings(
        result: IOperationResultInterface, fence: SettingsFence?, message: String = "",
        outcome: CandidateOutcome? = null,
        degraded: Boolean = outcome?.degraded == true,
        readOptions: Boolean = false,
    ) {
        if (fence == null) {
            replyOperation(result, ServiceOperationResult.failure(
                ServiceErrorCode.INTERNAL_ERROR, "Settings change was not confirmed",
            ))
        } else {
            replyOperation(result, ServiceOperationResult(
                success = true, message = Gson().toJson(SettingsReceipt(
                    fence, message, outcome?.stage, outcome?.rollback,
                    listenerFailure?.takeIf { it == fence }?.configRevision, degraded,
                    vpn = if (readOptions) {
                        val bound = delegate?.serviceState?.value?.first as? VpnService
                        vpnReadback(State.snapshot, State.options, bound?.currentReceipt())
                    } else null,
                )),
            ))
        }
    }

    // Validate the journal at dispatch, not in the callback of a Go operation
    // already covered by settingsGate.busy. A busy gate cannot hand off to Dart.
    private fun admitSettings(request: SettingsRequest, deadline: Long) {
        check(!restoring())
        checkSettings(request, deadline)
    }

    private fun settingsBlocked() = VpnRecoveryStore.access.current.blocked ||
        TaskRemovalStopStore.isRequested(this)

    private fun checkSettings(request: SettingsRequest, deadline: Long) {
        check(SystemClock.elapsedRealtime() < deadline)
        check(settingsGate.permits(request, currentSettings(), settingsBlocked()))
    }

    private val versions by lazy {
        RuntimeVersions(filesDir.canonicalFile, File(noBackupFilesDir, "runtime-versions").canonicalFile).also {
            it.recover(recoveryStore.peekValid()?.setup?.runtimeVersion)
        }
    }
    // Only touched under State.runLock. No pending authorization survives a
    // service incarnation, a new configuration revision or a physical stop.
    private var pendingRuntime: RuntimeCandidate? = null
    private var rejectedRuntime: Pair<SettingsFence, RuntimeImage>? = null
    private var preparedStart: SettingsFence? = null
    private var listenerFailure: SettingsFence? = null

    private fun discardRuntime() {
        pendingRuntime?.staged?.delete()
        pendingRuntime = null
        rejectedRuntime = null
        listenerFailure = null
        preparedStart = null
    }

    private fun publishRuntime(
        next: SessionSnapshot,
        options: VpnOptions?,
        authorize: Boolean,
        sync: Boolean = false,
        intent: Long = lifecycle.version,
        deadline: Long = Long.MAX_VALUE,
        witnessed: ManualResumeBinding? = savedManualResume,
    ): Boolean {
        val candidate = pendingRuntime
        if (candidate == null || (candidate.needsSync && !sync)) {
            if (sync) return false
            return options?.enable != true ||
                persistCheckpoint(next, next.state, options, authorize = authorize, witnessed = witnessed)
        }
        val owner = VpnRecoveryStore.access.current
        val init = JsonObject().apply {
            addProperty("home-dir", filesDir.path)
            addProperty("version", android.os.Build.VERSION.SDK_INT)
        }
        var setup = candidate.image.payload(init.toString())
        val fence = currentSettings() ?: return false
        fun owned() = currentSettings() == fence && lifecycle.version == intent &&
            lifecycle.allows(owner) && !TaskRemovalStopStore.isRequested(this) &&
            SystemClock.elapsedRealtime() < deadline
        return runCatching {
            check(options != null)
            candidate.publish(
                versions, fence.configRevision, sync, next.state == SessionState.RUNNING,
                ::owned,
            ) { durable ->
                setup = durable.payload(init.toString())
                val previous = if (candidate.image.degraded) {
                    recoveryStore.peekValid()?.takeIf { it.setup.runtimeVersion == durable.version }
                } else null
                if (options.enable) persistCheckpoint(
                    next, next.state, previous?.options ?: options, setup, authorize, witnessed,
                )
                else !sync || clearRecoveryCheckpoint("settings_vpn_disabled")
            }
            activeSetupPayload = setup
            settingsGate.publishSelectionRuntime(candidate.selectionImage)
            discardRuntime()
            true
        }.getOrDefault(false)
    }

    private suspend fun isolateUnconfirmedRuntime(receipt: SettingsFence) {
        if (!settingsGate.ownsRuntimeRepair(receipt, State.snapshot, settingsBlocked())) return
        settingsGate.isolateSelectionRuntime()
        discardRuntime()
        val result = stopPhysicalLocked()
        // A stop or revoke may have taken ownership during the Binder call.
        if (!settingsGate.ownsRuntimeRepair(receipt, State.snapshot, settingsBlocked())) return
        clearRecoveryCheckpoint("unconfirmed_runtime")
        val stopped = SessionSnapshot.stopped(ServiceErrorCode.INTERNAL_ERROR, "Runtime activation was not confirmed")
        val next = State.cleanup.resolveLocked(
            State.snapshot, delegateGeneration, delegate, result, CleanupReceipt(stopped),
        )
        if (result.success) State.options = null
        // The originating Binder service can already be destroyed. Let the
        // attached service publish the physical result and own cleanup retries.
        val finish = State.onVpnRevoked
        if (finish != null) finish(next)
        else {
            if (result.success) clearDelegate()
            State.snapshot = next
            if (!result.success) resumeCleanupLocked(detached = true)
        }
    }

    // Binder may time out without a Go callback. Never release its ticket
    // from a timer. Isolate only its physical session, after a short grace
    // period for an already queued callback to start controlled replay.
    private fun watchRuntimeCallback(receipt: SettingsFence, deadline: Long) = GlobalState.launch {
        delay((deadline - SystemClock.elapsedRealtime()).coerceAtLeast(0L) + 5_000L)
        runLock.withLock {
            if (settingsGate.busy) isolateUnconfirmedRuntime(receipt)
        }
    }

    // Go may have installed a failed candidate, or publication may have
    // failed after activation. An explicit degraded runtime may also differ
    // from the last complete image. Replay only its same-owner checkpoint. Release
    // runLock while Go parses, but reserve a fresh gate revision so a competing
    // writer cannot be mistaken for this compensating operation.
    private suspend fun undoRuntimeCommit(
        request: SettingsRequest,
        candidate: RuntimeCandidate,
        deadline: Long,
        result: IOperationResultInterface,
        original: CandidateOutcome = CandidateOutcome("commit", "Runtime version was not committed", "failed"),
        expired: Boolean = false,
    ) {
        settingsGate.isolateSelectionRuntime()
        checkSettings(request, deadline)
        check(candidate.receipt == request.expected)
        val previous = runCatching {
            val image = versions.latest(candidate.image.profileId, candidate.image.owner)
            val active = activeSetupPayload ?: recoveryStore.peekValid()?.setup
            check(image.version == active?.runtimeVersion && versions.baseline() == image.digest)
            image to versions.stage(image)
        }.getOrNull()
        discardRuntime()
        fun reply(fence: SettingsFence, restored: Boolean) {
            if (expired) {
                replySettings(result, null)
                return
            }
            val failure = original.copy(rollback = if (restored) "restored" else "failed")
            replySettings(result, fence, failure.message, failure)
        }
        if (previous == null) {
            isolateUnconfirmedRuntime(request.expected)
            replySettings(result, null)
            return
        }
        val (image, staged) = previous
        try {
            versions.requireSelected(image)
            checkSettings(request, deadline)
            val ticket = settingsGate.begin()
            val expected = request.expected.copy(configRevision = ticket)
            val watchdog = watchRuntimeCallback(expected, deadline)
            val data = JsonObject().apply {
                addProperty("stagedName", staged.name)
                addProperty("expectedSha256", image.digest)
                addProperty("setupData", image.setup)
            }.toString()
            try {
                Core.invokeAction(settingsCoreCommand("applyCandidate", data, ticket)) { raw ->
                    GlobalState.launch {
                        runLock.withLock {
                            if (!settingsGate.finish(ticket)) return@launch
                            watchdog.cancel()
                            try {
                                versions.requireSelected(image)
                                val replay = candidateOutcome(raw, ticket)
                                val verified = replay?.stage == "applied" &&
                                    versions.baseline() == image.digest &&
                                    delegate?.useService { it.isOperational() }?.getOrNull() ==
                                        (expected.state == SessionState.RUNNING)
                                checkSettings(request.copy(expected = expected), deadline)
                                check(verified)
                                val restored = settingsGate.confirmReplay(image, replay, verified)
                                reply(expected, restored)
                            } catch (_: Exception) {
                                isolateUnconfirmedRuntime(expected)
                                replySettings(result, null)
                            } finally {
                                staged.delete()
                            }
                        }
                    }
                }
            } catch (error: Exception) {
                settingsGate.finish(ticket)
                watchdog.cancel()
                isolateUnconfirmedRuntime(expected)
                throw error
            }
        } catch (error: Exception) {
            staged.delete()
            throw error
        }
    }

    private suspend fun applyRuntime(
        request: SettingsRequest, deadline: Long, result: IOperationResultInterface,
    ) {
        val id = requireNotNull(request.profileId)
        val owner = requireNotNull(request.profileOwner)
        val fallback = request.operation == "profileFallback"
        val profile = request.operation == "profileSetup" || fallback
        val input = if (fallback) {
            runLock.withLock {
                admitSettings(request, deadline)
                val rejected = requireNotNull(rejectedRuntime)
                check(rejected.first == request.expected && rejected.second.profileId == id &&
                    rejected.second.owner == owner)
                versions.latest(id, owner).also {
                    if (listenerFailure == request.expected) check(it.digest != rejected.second.digest)
                }
            }
        } else RuntimeImage(id, owner, requireNotNull(request.expectedSha256), requireNotNull(request.setupData))
        val source = if (fallback) null else verifiedSettingsCandidate(filesDir, request)
        val staged = versions.stage(input, source)
        var dispatched = false
        try {
            runLock.withLock {
                admitSettings(request, deadline)
                val pending = pendingRuntime
                val base = versions.baseline()
                request.currentSha256?.let { digest ->
                    if (pending?.receipt == request.expected) {
                        check(pending.baseDigest == base && pending.image.profileId == id && pending.image.owner == owner)
                    }
                    val current = if (pending?.receipt == request.expected) pending.staged
                        else File(filesDir.canonicalFile, "config.yaml")
                    verifySettingsDigest(current, digest)
                }
                versions.select(id, owner)
                checkSettings(request, deadline)
                val indexed = runCatching { versions.indexed(id, owner) }.getOrNull()
                val previous = pending?.image?.takeIf {
                    !it.degraded && it.owner == owner && it.profileId == id && it.digest == input.digest
                } ?: indexed
                val hotBase = if (request.operation == "updateConfig") {
                    check(pending == null && settingsGate.liveOverlay() == null &&
                        indexed != null && request.currentSha256 == base &&
                        indexed.digest == base && indexed.version == activeSetupPayload?.runtimeVersion)
                    base
                } else null
                val image = if (fallback) input else input.withConfirmedChoices(previous, hotBase)
                discardRuntime()
                val ticket = settingsGate.begin()
                val expected = request.expected.copy(configRevision = ticket)
                val watchdog = watchRuntimeCallback(expected, deadline)
                val data = JsonObject().apply {
                    addProperty("stagedName", staged.name)
                    addProperty("expectedSha256", image.digest)
                    addProperty("setupData", image.setup)
                    if (request.operation == "updateConfig") addProperty("hotData", request.data)
                }.toString()
                try {
                    Core.invokeAction(settingsCoreCommand("applyCandidate", data, ticket)) { raw ->
                        GlobalState.launch {
                            runLock.withLock {
                                if (!settingsGate.finish(ticket)) return@launch
                                watchdog.cancel()
                                val outcome = candidateOutcome(raw, ticket)
                                try {
                                    if (expected.sessionId != State.snapshot.sessionId) {
                                        replySettings(result, null)
                                        return@launch
                                    }
                                    if (outcome == null || outcome.rollback == "failed") {
                                        settingsGate.isolateSelectionRuntime()
                                    }
                                    checkNotNull(outcome)
                                    if (outcome.stage in setOf("input", "parse") || outcome.rollback == "restored") {
                                        settingsGate.retainSelectionRuntime(request.expected.configRevision)
                                    }
                                    val owned = request.copy(expected = expected)
                                    checkSettings(owned, deadline)
                                    versions.requireSelected(image)
                                    val candidate = RuntimeCandidate(
                                        image.copy(degraded = outcome.degraded), staged, expected, !profile, base, fallback,
                                    )
                                    if (permitsRuntimeReplay(owned, candidate, outcome)) {
                                        undoRuntimeCommit(owned, candidate, deadline, result, outcome)
                                        return@launch
                                    }
                                    check(outcome.rollback != "failed" || expected.state == SessionState.STOPPED)
                                    if (outcome.stage == "applied") {
                                        val running = expected.state == SessionState.RUNNING
                                        if (running) {
                                            check(delegate?.useService { it.isOperational() }?.getOrNull() == true)
                                            checkSettings(owned, deadline)
                                        }
                                        pendingRuntime = candidate
                                        if (running && profile) {
                                            val intent = lifecycle.version
                                            val committed = publishProfileWithIpv6(
                                                State.options, request.data,
                                                reconfigure = { reconfigureSettings(it, intent).isEmpty() },
                                                publish = {
                                                    publishRuntime(
                                                        State.snapshot, State.options, false,
                                                        intent = intent, deadline = deadline,
                                                    )
                                                },
                                                isolate = { isolateUnconfirmedRuntime(expected) },
                                            )
                                            // A TUN replacement advances the physical session epoch.
                                            val after = currentSettings()
                                            if (committed) {
                                                val receipt = after?.takeIf {
                                                    it.sessionId == expected.sessionId && it.state == expected.state &&
                                                        it.configRevision == expected.configRevision &&
                                                        lifecycle.version == intent && !settingsBlocked()
                                                }
                                                replySettings(result, receipt, outcome.message, outcome)
                                            } else {
                                                val repair = checkNotNull(settingsGate.replayFence(
                                                    expected, State.snapshot, after, settingsBlocked(),
                                                ))
                                                undoRuntimeCommit(
                                                    owned.copy(expected = repair), candidate.copy(receipt = repair),
                                                    deadline, result,
                                                )
                                            }
                                            return@launch
                                        }
                                    } else if (permitsProfileRetry(owned, outcome)) {
                                        rejectedRuntime = expected to image
                                    }
                                    replySettings(result, expected, outcome.message, outcome)
                                } catch (_: Exception) {
                                    discardRuntime()
                                    if (outcome == null || outcome.stage == "applied" ||
                                        outcome.rollback == "failed") {
                                        val repair = settingsGate.replayFence(
                                            expected, State.snapshot, currentSettings(), settingsBlocked(),
                                        )
                                        if (repair != null && !restoring()) {
                                            // Use a new internal budget, not the stale caller's
                                            // deadline. Only profile setup permits a paused replay.
                                            try {
                                                undoRuntimeCommit(
                                                    request.copy(expected = repair, operation = "profileSetup"),
                                                    RuntimeCandidate(image, staged, repair, false, base, fallback),
                                                    SystemClock.elapsedRealtime() + 30_000L, result, expired = true,
                                                )
                                                return@launch
                                            } catch (_: Exception) {
                                                // No replay dispatched. Fail closed below.
                                            }
                                        }
                                        isolateUnconfirmedRuntime(expected)
                                    }
                                    replySettings(result, null)
                                } finally {
                                    if (pendingRuntime?.staged != staged) staged.delete()
                                }
                            }
                        }
                    }
                    dispatched = true
                } catch (failure: Exception) {
                    settingsGate.finish(ticket)
                    watchdog.cancel()
                    isolateUnconfirmedRuntime(expected)
                    throw failure
                }
            }
        } finally {
            if (!dispatched) staged.delete()
        }
    }

    private val selectionCommitter = SelectionCommitter()

    private suspend fun submitSelection(
        request: SettingsRequest, deadline: Long, result: IOperationResultInterface,
    ) {
        val receipt = runLock.withLock {
            admitSettings(request, deadline)
            val fence = request.expected
            val id = requireNotNull(request.profileId)
            val owner = requireNotNull(request.profileOwner)
            val pending = pendingRuntime
            // A profile can be materialized while stopped or paused. Never
            // promote it as a side effect of a choice made before activation.
            if (pending != null) check(!pending.needsSync && pending.receipt == fence)
            val indexed = runCatching { versions.indexed(id, owner) }.getOrNull()
            val overlay = if (pending == null) settingsGate.liveOverlay() else null
            val image = pending?.selectionImage ?: overlay ?: requireNotNull(indexed)
            check(image.profileId == id && image.owner == owner)
            val durable = if (overlay == null) image.durableSelectionBase(indexed) else null
            val runningVpn = fence.state != SessionState.STOPPED && State.options?.enable == true
            val checkpoint = if (runningVpn && durable != null) {
                requireNotNull(recoveryStore.peekValid()).also {
                    check(it.sessionId == fence.sessionId && it.setup.runtimeVersion == durable.version)
                }
            } else null
            val active = checkpoint?.setup ?: activeSetupPayload
            if (pending == null && overlay == null) check(active?.runtimeVersion == image.version)
            fun owned() = runCatching {
                checkSettings(request, deadline)
                versions.requireSelected(image)
                true
            }.getOrDefault(false)
            if (!owned()) return@withLock null
            if (request.operation == "selectionSnapshot") {
                return@withLock SettingsReceipt(
                    fence, "", "selected", selection = image.confirmedChoices(),
                    sequenceFloor = selectionCommitter.floor(fence), degraded = image.degraded,
                )
            }
            val intent = SelectionIntent.parse(request.data)
            selectionCommitter.submit(
                fence, image, intent, request.operation == "selectionStatus", ::owned,
                core = { command, epoch, write ->
                    observeSelection(command, image.digest, epoch, write, image.degraded) { data, callback ->
                        Core.invokeAction(data) { callback(it) }
                    }
                },
                persist = { next ->
                    runCatching {
                        check(owned())
                        if (durable != null) {
                            val confirmed = if (pending == null) next else durable.selected(intent)
                            versions.updateSelection(durable, confirmed) {
                                owned() && (checkpoint == null || recoveryStore.save(
                                    checkpoint.copy(
                                        setup = confirmed.payload(checkpoint.setup.initParamsJson),
                                        updatedAt = System.currentTimeMillis(),
                                    ),
                                ))
                            }
                            if (active != null && active.runtimeVersion == durable.version) {
                                activeSetupPayload = confirmed.payload(active.initParamsJson)
                            }
                        }
                        if (pending != null) pendingRuntime = pending.withSelection(next)
                        else if (next.degraded) settingsGate.publishSelectionRuntime(next)
                        true
                    }.getOrDefault(false)
                },
            )?.takeIf { owned() }?.copy(degraded = image.degraded)
        }
        if (receipt == null) replySettings(result, null)
        else replyOperation(result, ServiceOperationResult(success = true, message = Gson().toJson(receipt)))
    }

    private suspend fun submitSettings(
        request: SettingsRequest, deadline: Long, result: IOperationResultInterface,
    ) {
        val method = request.operation
        if (method == "prepareRestore") {
            runLock.withLock {
                check(SystemClock.elapsedRealtime() < deadline && restoring())
                val transition = recoveryJob?.isActive == true || State.recoveryClaim != null ||
                    State.cleanup.receiptLocked() != null || pendingRuntime?.needsSync == true
                check(settingsGate.prepareRestore(
                    request, currentSettings(), File(filesDir.canonicalFile, ".restore-pending"), transition,
                ))
                lifecycle.invalidate()
                val retained = pendingRuntime
                pendingRuntime = null
                discardRuntime()
                val refreshed = checkNotNull(currentSettings())
                // An unactivated candidate remains subject to source ownership.
                // If Dart rolls back, the existing paused session can resume it.
                pendingRuntime = retained?.copy(receipt = refreshed)
                val after = refreshed.exposedForRestore(true)
                val receipt = SettingsReceipt(after, "", "restorePrepared", operationId = request.data)
                replyOperation(result, ServiceOperationResult(success = true, message = Gson().toJson(receipt)))
            }
            return
        }
        check(!restoring())
        if (method.isSelectionCommand()) {
            submitSelection(request, deadline, result)
            return
        }
        if (method in setOf("profileSetup", "profileFallback", "setupConfig", "updateConfig")) {
            applyRuntime(request, deadline, result)
            return
        }
        runLock.withLock {
            val intent = lifecycle.version
            admitSettings(request, deadline)
            val pending = requireNotNull(pendingRuntime)
            check(pending.needsSync && pending.receipt == request.expected)
            versions.requireSelected(pending.image)
            val message = when (method) {
                "reconfigure" -> reconfigureSettings(
                    Gson().fromJson(request.data, VpnOptions::class.java), intent,
                )
                "sync" -> {
                    val state = JsonParser.parseString(request.data).asJsonObject
                    val params = NotificationParams(
                        title = state.get("currentProfileName").asString,
                        stopText = state.get("stopText").asString,
                        onlyStatisticsProxy = state.get("onlyStatisticsProxy").asBoolean,
                    )
                    checkSettings(request, deadline)
                    check(delegate?.useService { it.isOperational() }?.getOrNull() == true)
                    checkSettings(request, deadline)
                    if (publishRuntime(State.snapshot, State.options, true, true, intent, deadline)) {
                        State.notificationParamsFlow.value = params
                        ""
                    } else "Runtime version was not committed"
                }
                else -> error("Unknown settings operation")
            }
            val current = currentSettings()
            val owned = current?.state == SessionState.RUNNING &&
                current.sessionId == request.expected.sessionId && intent == lifecycle.version &&
                !VpnRecoveryStore.access.current.blocked && SystemClock.elapsedRealtime() < deadline
            if (owned && method == "reconfigure") {
                pendingRuntime = pending.copy(receipt = current)
            }
            replySettings(result, current.takeIf { owned }, message, degraded = pending.image.degraded)
        }
    }

    private suspend fun reconfigureSettings(options: VpnOptions, intent: Long): String {
        val owner = VpnRecoveryStore.access.current
        val original = State.snapshot
        val previous = State.options ?: return "VPN options unavailable"
        var touched = false
        fun currentIntent() = lifecycle.ownsSettings(intent, owner, touched) &&
            !TaskRemovalStopStore.isRequested(this@RemoteService)
        suspend fun replace(next: VpnOptions) {
            check(currentIntent()) { "Settings superseded by stop/pause" }
            // Validate all routes before touching the current TUN.
            next.getIpv4RouteAddress()
            next.getIpv6RouteAddress()
            check(currentIntent()) { "Settings superseded before handover" }
            touched = true
            val stopped = delegate?.useService(timeoutMillis = 10_000L) {
                it.stop()
            }?.getOrThrow()
            check(stopped == null || stopped.success) { "VPN stop failed" }
            check(clearDelegate(owner)) { "Settings superseded during shutdown" }
            check(currentIntent()) { "Settings superseded by stop/pause" }
            State.options = next
            // Replacing a TUN does not end the current foreground visit. In
            // particular a locked phone cannot reconstruct it from usage events.
            val starting = original.copy(state = SessionState.STARTING)
            handoverStarting = starting
            applySession(starting)
            ensurePhysicalDelegateLocked(next)
            check(currentIntent()) { "Settings superseded by stop/pause" }
            val started = delegate?.useService {
                check(currentIntent()) { "Settings superseded by stop/pause" }
                it.start()
            }?.getOrThrow()
            check(started?.success == true) { started?.message ?: "VPN start failed" }
            check(currentIntent()) { "Settings superseded by stop/pause" }
            // sync commits options and runtime bytes together. A crash during
            // handover must leave the earlier checkpoint internally consistent.
            applySession(original)
        }
        try {
            replace(options)
            return ""
        } catch (error: Exception) {
            // Finish or restore under runLock before handing over to
            // queued non-terminal commands. Stop/revoke take ownership.
            if (touched && currentIntent()) {
                try {
                    replace(previous)
                } catch (restoreError: Exception) {
                    if (currentIntent()) {
                        rollbackStart(ServiceErrorCode.INTERNAL_ERROR, restoreError.message)
                    }
                }
            }
            if (touched && delegate == null && !currentIntent()) {
                // Stop arrived between detach and bind. The old service
                // has stopped and no replacement has been dispatched.
                applySession(SessionSnapshot.stopped())
            }
            return error.message?.takeIf { it.isNotBlank() } ?: "VPN settings handover failed"
        } finally {
            handoverStarting = null
        }
    }

    private val binder = object : IRemoteInterface.Stub() {
        override fun settings(request: String, deadline: Long, result: IOperationResultInterface) {
            launch {
                try {
                    if (request.isEmpty()) {
                        runLock.withLock {
                            replySettings(result, currentSettings()?.exposedForRestore(restoring()).takeIf {
                                SystemClock.elapsedRealtime() < deadline
                            }, readOptions = true)
                        }
                    } else {
                        submitSettings(Gson().fromJson(request, SettingsRequest::class.java), deadline, result)
                    }
                } catch (_: Exception) {
                    replySettings(result, null)
                }
            }
        }

        override fun invokeAction(data: String, callback: ICallbackInterface) {
            if (restoring()) {
                forwardCoreResult(null, callback)
                return
            }
            val mutation = isCoreConfigMutation(data)
            if (!mutation) {
                Core.invokeAction(data) { forwardCoreResult(it, callback) }
                return
            }
            val generation = lifecycle.version
            // Existing entry points must participate even without a settings
            // fence, including initial core setup and older debounced updates.
            launch {
                runLock.withLock {
                    val method = runCatching { JsonParser.parseString(data).asJsonObject.get("method").asString }.getOrNull()
                    if (restoring() || generation != lifecycle.version ||
                        method in setOf("applyCandidate", "selectionCommit") ||
                        (versions.managed && method in setOf("setupConfig", "updateConfig", "changeProxy", "unfixProxy")) ||
                        settingsGate.busy || State.settingsInstance != settingsInstance) {
                        forwardCoreResult(null, callback)
                        return@withLock
                    }
                    discardRuntime()
                    val ticket = settingsGate.begin()
                    try {
                        Core.invokeAction(data) { raw ->
                            GlobalState.launch {
                                runLock.withLock { settingsGate.finish(ticket) }
                                forwardCoreResult(raw, callback)
                            }
                        }
                    } catch (_: Exception) {
                        settingsGate.finish(ticket)
                        forwardCoreResult(null, callback)
                    }
                }
            }
        }

        private fun forwardCoreResult(payload: String?, callback: ICallbackInterface) {
            launch {
                runCatching {
                    val chunks = payload?.chunkedForAidl().orEmpty()
                    val sent = sendAcknowledgedChunks(chunks) { chunk, last, ack ->
                        callback.onResult(chunk, last, ack.asAidlAck())
                    }
                    if (!sent) callback.onResult(null, true, null)
                }
            }
        }

        override fun quickSetup(
            initParamsString: String,
            setupParamsString: String,
            result: IOperationResultInterface,
        ) {
            val intent = lifecycle.version
            launch {
                runLock.withLock {
                    if (restoring() || intent != lifecycle.version || State.snapshot.state != SessionState.STOPPED) {
                        replyOperation(result, ServiceOperationResult.failure(
                            ServiceErrorCode.INTERNAL_ERROR, "Setup superseded or session already active",
                        ))
                        return@withLock
                    }
                    val payload = QuickSetupPayload(initParamsString, setupParamsString)
                    val operationResult = quickSetupAwait(payload)
                    if (operationResult.success && intent == lifecycle.version) preparedStart = currentSettings()
                    // A setup error is not evidence that the physical VPN stopped.
                    replyOperation(result, operationResult)
                }
            }
        }

        override fun updateNotificationParams(params: NotificationParams?) {
            State.notificationParamsFlow.tryEmit(params)
        }


        override fun startService(
            options: VpnOptions,
            runtime: Long,
            result: IOperationResultInterface,
        ) {
            GlobalState.log("remote startService")
            handleStartService(options, runtime, result)
        }

        override fun stopService(result: IOperationResultInterface) {
            handleStopService(result)
        }

        override fun stopSession(expectedSessionId: Long, result: IOperationResultInterface) {
            handleStopService(result, expectedSessionId)
        }

        override fun clearTaskRemovalStop() {
            TaskRemovalStopStore.clear(this@RemoteService)
        }

        override fun setEventListener(eventListener: IEventInterface?) {
            GlobalState.log("RemoveEventListener ${eventListener == null}")
            when (eventListener != null) {
                true -> Core.callSetEventListener {
                    launch {
                        runCatching {
                            val id = UUID.randomUUID().toString()
                            var index = 0
                            val sent = sendAcknowledgedChunks(it?.chunkedForAidl().orEmpty()) { chunk, last, ack ->
                                eventListener.onEvent("$id:${index++}", chunk, last, ack.asAidlAck())
                            }
                            if (!sent) eventListener.onEvent(id, null, true, null)
                        }
                    }
                }

                false -> Core.callSetEventListener(null)
            }
        }

        override fun getRunTime(): Long {
            return State.snapshot.takeIf { it.state == SessionState.RUNNING }?.startedAt ?: 0L
        }

        override fun getSmartPauseDiagnostics(): String = SmartPauseDiagnostics.toJson(
            smartPauseConfig, smartPausePolicy.manualOverride, latestPhysicalNetwork,
        )

        override fun getSessionSnapshot(): SessionSnapshot {
            val snapshot = exposedSnapshot()
            Phase4Mark.emit(
                "vpn_snapshot",
                mapOf(
                    "layer" to "remote_binder",
                    "state" to snapshot.state,
                    "session_id" to snapshot.sessionId,
                    "smart_paused" to snapshot.smartPaused,
                ),
            )
            return snapshot
        }

        override fun smartStop(result: IResultInterface) {
            val intent = lifecycle.smartRequest() ?: return result.onResult(0)
            resetAllPolicyRetries()
            Phase4Mark.emit(
                "smart_stop_begin",
                mapOf("state" to State.snapshot.state, "session_id" to State.snapshot.sessionId),
            )
            launch {
                runLock.withLock {
                    if (intent != lifecycle.version || VpnRecoveryStore.access.current.blocked) {
                        result.onResult(0)
                        return@withLock
                    }
                    // Already stopped — return success (idempotent)
                    val current = State.snapshot
                    if (current.state == SessionState.PAUSED) {
                        Phase4Mark.emit(
                            "smart_stop_complete",
                            mapOf("result_class" to "idempotent", "state" to current.state),
                        )
                        result.onResult(1)
                        return@withLock
                    }
                    if (current.state != SessionState.RUNNING) {
                        Phase4Mark.emit(
                            "smart_stop_complete",
                            mapOf("result_class" to "rejected", "state" to current.state),
                        )
                        result.onResult(0)
                        return@withLock
                    }
                    val success = transitionSmartPauseLocked(current, true, "manual")
                    if (success) {
                        Phase4Mark.emit(
                            "smart_stop_complete",
                            mapOf("result_class" to "success", "state" to State.snapshot.state),
                        )
                        result.onResult(1)
                    } else {
                        Phase4Mark.emit(
                            "smart_stop_complete",
                            mapOf("result_class" to "service_unavailable", "state" to current.state),
                        )
                        result.onResult(0)
                    }
                }
            }
        }

        override fun smartResume(sessionId: Long, startedAt: Long, result: IResultInterface) {
            if (restoring() || !State.snapshot.canResumeSession(sessionId, startedAt)) {
                return result.onResult(0)
            }
            val intent = lifecycle.smartRequest() ?: return result.onResult(0)
            resetAllPolicyRetries()
            Phase4Mark.emit(
                "smart_resume_begin",
                mapOf("state" to State.snapshot.state, "session_id" to State.snapshot.sessionId),
            )
            launch {
                runLock.withLock {
                    if (intent != lifecycle.version || VpnRecoveryStore.access.current.blocked) {
                        result.onResult(0)
                        return@withLock
                    }
                    if (restoring()) return@withLock result.onResult(0)
                    // Only a physically operational RUNNING session is
                    // idempotent. A stale snapshot must not confirm resume.
                    val current = State.snapshot
                    if (!current.canResumeSession(sessionId, startedAt)) {
                        return@withLock result.onResult(0)
                    }
                    if (current.state != SessionState.PAUSED) {
                        val operational = if (current.state == SessionState.RUNNING) {
                            delegate?.useService { it.isOperational() }?.getOrNull() == true
                        } else {
                            false
                        }
                        if (intent != lifecycle.version || VpnRecoveryStore.access.current.blocked) {
                            result.onResult(0)
                            return@withLock
                        }
                        if (current.state == SessionState.RUNNING && !operational) {
                            BetaDiagnostics.signal("session_not_operational")
                            rollbackStart(ServiceErrorCode.SERVICE_DISCONNECTED, "RUNNING session is not operational")
                        }
                        Phase4Mark.emit(
                            "smart_resume_complete",
                            mapOf(
                                "result_class" to if (operational) "idempotent" else "rejected",
                                "state" to State.snapshot.state,
                            ),
                        )
                        result.onResult(current.takeIf { operational }?.startedAt ?: 0L)
                        return@withLock
                    }
                    val options = State.options
                    if (options == null || delegate == null) {
                        result.onResult(0)
                        return@withLock
                    }
                    val success = resumePausedSessionLocked(current, PausedResumeSource.USER)
                    if (success) {
                        Phase4Mark.emit(
                            "smart_resume_complete",
                            mapOf("result_class" to "success", "state" to State.snapshot.state),
                        )
                        result.onResult(current.startedAt)
                    } else {
                        Phase4Mark.emit(
                            "smart_resume_complete",
                            mapOf("result_class" to "tun_start_failed", "state" to current.state),
                        )
                        result.onResult(0)
                    }
                }
            }
        }

        override fun setSmartStopped(value: Boolean) {
            if (State.snapshot.smartPaused != value) {
                GlobalState.log("Ignoring stale smart-pause flag; physical service state is authoritative")
            }
        }

        override fun isSmartStopped(): Boolean {
            return State.snapshot.smartPaused
        }

        override fun updateSmartPauseConfig(
            enabled: Boolean,
            trustedNetworks: MutableList<String>?,
            closeConnections: Boolean,
            triggerApplications: MutableList<String>?,
        ) {
            resetAllPolicyRetries()
            val networks = trustedNetworks.orEmpty().map(String::trim).filter(String::isNotEmpty)
            val applications = triggerApplications.orEmpty().map(String::trim).filter(String::isNotEmpty).distinct()
            val nextConfig = SmartPauseConfig(enabled, networks, closeConnections, applications)
            smartPauseConfig = nextConfig
            getSharedPreferences(SMART_PAUSE_PREFERENCES, Context.MODE_PRIVATE).edit()
                .putBoolean(KEY_ENABLED, enabled)
                .putStringSet(KEY_NETWORKS, networks.toSet())
                .putStringSet(KEY_APPLICATIONS, applications.toSet())
                .putBoolean(KEY_CLOSE_CONNECTIONS, closeConnections)
                .apply()
            updateForegroundAppObserver()
            requestSmartPauseEvaluation(PhysicalNetworkUpdateReason.CONFIG_CHANGE.name)
            launch {
                networkObserveModule.controlPlane.refresh(
                    PhysicalNetworkUpdateReason.CONFIG_CHANGE,
                )
                requestSmartPauseEvaluation(PhysicalNetworkUpdateReason.CONFIG_CHANGE.name)
            }
        }

        override fun reevaluateSmartPause(result: IResultInterface) {
            launch {
                networkObserveModule.controlPlane.refresh(
                    PhysicalNetworkUpdateReason.APP_FOREGROUND,
                )
                val generation = requestSmartPauseEvaluation(
                    PhysicalNetworkUpdateReason.APP_FOREGROUND.name,
                )
                policyExecutor.await(generation)
                result.onResult(1L)
            }
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (
            intent?.action == ACTION_STOP_AFTER_TASK_REMOVED ||
            TaskRemovalStopStore.isRequested(this)
        ) {
            requestTaskRemovalStop()
            return START_NOT_STICKY
        }
        if (restoring()) {
            if (!SessionState.keepsRemoteService(State.snapshot.state)) stopSelfResult(startId)
            return START_NOT_STICKY
        }
        if (!shouldKeepVpnServiceSticky(forceNonSticky, checkpointValid = true)) {
            return START_NOT_STICKY
        }
        val checkpoint = recoveryStore.readValid()
        val recoveryOrSystemRestart =
            intent == null || intent.action == ACTION_RECOVER_FROM_VPN_SERVICE
        if (shouldStopOrphanStartedService(
                checkpointValid = checkpoint != null,
                taskRemovalStopRequested = false,
                recoveryOrSystemRestart = recoveryOrSystemRestart,
                sessionKeepsService = SessionState.keepsRemoteService(State.snapshot.state),
            )
        ) {
            stopSelfResult(startId)
            return START_NOT_STICKY
        }
        if (checkpoint == null) {
            return START_NOT_STICKY
        }
        if (shouldStartStickyRecovery(
                recoveryRequested = intent == null ||
                    intent.action == ACTION_RECOVER_FROM_VPN_SERVICE,
                checkpointValid = true,
                recoveryAlreadyActive = recoveryJob?.isActive == true,
            )
        ) {
            Phase4Mark.emit(
                "vpn_process_recovery",
                mapOf(
                    "phase" to "scheduled",
                    "checkpoint_state" to checkpoint.state,
                    "prior_failures" to checkpoint.recoveryFailures,
                ),
            )
            synchronized(lifecycle) {
                val recovery = RecoveryOwner(checkpoint)
                if (recoveryJob?.isActive != true && !forceNonSticky &&
                    State.snapshot.state == SessionState.STOPPED
                ) {
                    queuedRecovery.schedule(recovery.claim)
                    recoveryJob = launch { recoverFromCheckpoint(recovery) }.also { job ->
                        job.invokeOnCompletion {
                            synchronized(lifecycle) { queuedRecovery.clear(recovery.claim) }
                        }
                    }
                }
            }
        }
        return START_STICKY
    }

    override fun onBind(intent: Intent?): IBinder {
        return binder
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        requestTaskRemovalStop()
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        if (State.settingsInstance == settingsInstance) State.settingsInstance = null
        if (State.onVpnRevoked === finishVpnRevocation) State.onVpnRevoked = null
        if (State.onDelegateDisconnected === disconnected) State.onDelegateDisconnected = null
        foregroundAppObserver.close()
        networkObserveModule.controlPlane.detach()
        resetAllPolicyRetries()
        policyExecutor.close()
        runBlocking {
            withTimeoutOrNull(2_000L) {
                networkObserverJob?.cancelAndJoin()
                networkObserverJob = null
                runCatching { networkObserveModule.uninstall() }
            }
        }
        if (SessionState.keepsRemoteService(State.snapshot.state)) {
            GlobalState.log(
                "RemoteService onDestroy with active session ${State.snapshot.state}; keeping VPN"
            )
            serviceJob.cancel()
            if (State.snapshot.state == SessionState.STOPPING) {
                GlobalState.launch {
                    runLock.withLock { resumeCleanupLocked(detached = true) }
                }
            }
            super.onDestroy()
            return
        }
        // A leftover binding must not be discarded on timeout. The old
        // Service main thread cannot wait for a non-cancellable Go call.
        val orphan = delegate
        if (orphan != null) GlobalState.launch {
            runLock.withLock {
                if (State.settingsInstance != null || delegate !== orphan ||
                    State.snapshot.state != SessionState.STOPPED) return@withLock
                val previous = State.snapshot
                val stopping = SessionTransitions.stopping(previous.copy(sessionId = sessionCounter.incrementAndGet()))
                State.snapshot = stopping
                val result = stopPhysicalLocked(1_500L)
                if (result.success) {
                    clearDelegate()
                    State.snapshot = previous
                } else {
                    State.snapshot = State.cleanup.resolveLocked(
                        stopping, delegateGeneration, orphan, result, CleanupReceipt(previous),
                    )
                    resumeCleanupLocked(detached = true)
                }
            }
        }
        Core.callSetEventListener(null)
        serviceJob.cancel()
        GlobalState.log("Remote service destroy")
        super.onDestroy()
    }

    companion object {
        internal const val ACTION_RECOVER_FROM_VPN_SERVICE =
            "com.follow.clash.service.action.RECOVER_VPN"
        internal const val ACTION_STOP_AFTER_TASK_REMOVED =
            "com.follow.clash.service.action.STOP_AFTER_TASK_REMOVED"
        private const val SMART_PAUSE_PREFERENCES = "smart_pause_control"
        private const val KEY_ENABLED = "enabled"
        private const val KEY_NETWORKS = "trusted_networks"
        private const val KEY_APPLICATIONS = "trigger_applications"
        private const val KEY_CLOSE_CONNECTIONS = "close_connections"
        private val RETRY_DELAYS = longArrayOf(500L, 1_500L, 3_000L)
    }
}
