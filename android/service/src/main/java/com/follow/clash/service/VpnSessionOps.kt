package com.follow.clash.service

import android.content.Context
import com.follow.clash.common.BetaDiagnostics
import com.follow.clash.common.Phase4Mark
import com.follow.clash.service.models.ServiceErrorCode
import com.follow.clash.service.models.ServiceOperationResult
import com.follow.clash.service.models.SessionSnapshot
import com.follow.clash.service.models.SessionState
import com.follow.clash.service.models.SessionTransitions
import com.follow.clash.service.models.VpnOptions
import com.follow.clash.service.models.getIpv4RouteAddress
import com.follow.clash.service.models.getIpv6RouteAddress
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/** Internal session start/stop/rollback, Smart-Pause, and TUN reconfiguration helpers for [VpnController]. */
internal object VpnSessionOps {
    suspend fun startServiceLocked(
        app: Context,
        nextOptions: VpnOptions,
        runTime: Long,
        start: ServiceLifecycle.Start,
    ): ServiceOperationResult {
        if (restorePending(app.filesDir) || VpnController.sessionSnapshot.state == SessionState.STOPPING ||
            SettingsCoordinator.isBusy() || !VpnController.lifecycle.accept(start)
        ) {
            return ServiceOperationResult.failure(ServiceErrorCode.INTERNAL_ERROR, "Superseded start")
        }
        var current = VpnController.sessionSnapshot
        if (current.state == SessionState.STOPPED && SettingsCoordinator.isManaged(app) &&
            !SettingsCoordinator.verifyStartConfiguration(current, start.version - 1)
        ) {
            BetaDiagnostics.signal("start_configuration_rejected")
            return ServiceOperationResult.failure(ServiceErrorCode.INTERNAL_ERROR, "Configuration setup expired")
        }
        if (!SettingsCoordinator.mayActivateRuntime(app)) {
            BetaDiagnostics.signal("start_configuration_rejected")
            return ServiceOperationResult.failure(ServiceErrorCode.INTERNAL_ERROR, "Configuration was replaced")
        }
        if (current.state == SessionState.RUNNING) {
            if (canReuseRunningSession(current.state, VpnController.activeService?.isOperational() == true)) {
                VpnController.options = nextOptions
                VpnController.applySession(app, current)
                return ServiceOperationResult.success(current.startedAt)
            }
            BetaDiagnostics.signal("session_not_operational")
            val stopped = VpnController.stopPhysicalLocked(app)
            if (!stopped.success) {
                VpnController.applySession(app, SessionSnapshot.stopped(stopped.errorCode, stopped.message))
                return stopped
            }
            VpnController.detachActiveServiceLocked()
            VpnController.applySession(app, SessionSnapshot.stopped())
            current = VpnController.sessionSnapshot
        }
        if (current.state == SessionState.PAUSED) {
            VpnController.options = nextOptions
            val resumed = resumePausedSessionLocked(app, current, PausedResumeSource.USER)
            return if (resumed) ServiceOperationResult.success(current.startedAt)
            else ServiceOperationResult.failure(ServiceErrorCode.TUN_START_FAILED, "Paused session failed to resume")
        }
        if (current.state != SessionState.STOPPED) {
            return ServiceOperationResult.failure(ServiceErrorCode.INTERNAL_ERROR, "Session is busy: ${current.state}")
        }
        return startFreshSessionLocked(app, nextOptions, runTime, start.version)
    }

    private suspend fun startFreshSessionLocked(
        context: Context,
        nextOptions: VpnOptions,
        runTime: Long,
        startVersion: Long,
    ): ServiceOperationResult {
        val sessionId = VpnController.sessionCounter.incrementAndGet()
        val startedAt = runTime.takeIf { it > 0L } ?: System.currentTimeMillis()
        VpnController.options = nextOptions
        VpnController.applySession(context, SessionTransitions.starting(sessionId, startedAt))
        return try {
            val service = VpnController.startAndAwaitPhysicalService(context, nextOptions)
            val serviceResult = service?.start() ?: ServiceOperationResult.failure(
                ServiceErrorCode.SERVICE_DISCONNECTED, "Background service is unavailable",
            )
            if (!serviceResult.success) {
                withContext(NonCancellable) {
                    rollbackStart(context, serviceResult.errorCode, serviceResult.message)
                    SettingsCoordinator.recordStartListenerFailure(
                        context, startVersion, serviceResult.errorCode, VpnController.activeService == null,
                    )
                }
                return serviceResult
            }
            val running = SessionTransitions.running(VpnController.sessionSnapshot)
            SmartPauseController.beginFreshSession()
            if (!SettingsCoordinator.publishRuntime(context, running, nextOptions, intent = startVersion)) {
                withContext(NonCancellable) {
                    rollbackStart(context, ServiceErrorCode.INTERNAL_ERROR, "Runtime configuration commit failed")
                }
                return ServiceOperationResult.failure(ServiceErrorCode.INTERNAL_ERROR, "Runtime configuration commit failed")
            }
            VpnController.applySession(context, running)
            SmartPauseController.requestEvaluation("session_started")
            ServiceOperationResult.success(startedAt)
        } catch (e: Exception) {
            withContext(NonCancellable) {
                rollbackStart(context, ServiceErrorCode.INTERNAL_ERROR, e.message)
            }
            if (e is CancellationException) throw e
            ServiceOperationResult.failure(ServiceErrorCode.INTERNAL_ERROR, e.message)
        }
    }

    suspend fun rollbackStart(context: Context, errorCode: String?, message: String?) {
        val cleanupResult = VpnController.stopPhysicalLocked(context)
        val stopped = SessionSnapshot.stopped(errorCode ?: cleanupResult.errorCode, message ?: cleanupResult.message)
        VpnController.detachActiveServiceLocked()
        VpnController.options = null
        VpnController.applySession(context, stopped)
    }

    suspend fun stopActiveSessionLocked(context: Context): ServiceOperationResult {
        val current = VpnController.sessionSnapshot
        val alreadyStopped = current.state == SessionState.STOPPED
        if (!alreadyStopped) VpnController.applySession(context, SessionTransitions.stopping(current))
        val stopResult = VpnController.stopPhysicalLocked(context)
        if (!stopResult.success) {
            VpnController.detachActiveServiceLocked()
            VpnController.options = null
            VpnController.applySession(context, SessionSnapshot.stopped(stopResult.errorCode, stopResult.message))
            return stopResult
        }
        coreLifecycleAction("resetTraffic")
        if (!alreadyStopped) coreLifecycleAction("forceGc")
        VpnController.detachActiveServiceLocked()
        VpnController.options = null
        VpnController.applySession(context, SessionSnapshot.stopped())
        return stopResult
    }

    suspend fun reconcileSmartPause(context: Context, reason: String) {
        VpnController.runLock.withLock {
            if (restorePending(context.filesDir)) return@withLock
            SmartPauseController.reconcileLocked(context, reason) { action ->
                val current = VpnController.sessionSnapshot
                when (action) {
                    SmartPauseAction.PAUSE -> transitionSmartPauseLocked(
                        context, current, pause = true, source = "native_policy",
                        trigger = SmartPauseController.triggerLabel(SmartPauseController.currentNetworkState()),
                    )
                    SmartPauseAction.START -> resumePausedSessionLocked(context, current, PausedResumeSource.POLICY)
                    else -> null
                }
            }
        }
    }

    suspend fun transitionSmartPauseLocked(
        context: Context,
        current: SessionSnapshot,
        pause: Boolean,
        source: String,
        trigger: String? = null,
        witnessed: ManualResumeBinding? = null,
    ): Boolean {
        val owner = VpnController.lifecycle.currentAccess
        if (!VpnController.lifecycle.allows(owner) ||
            (!pause && (SettingsCoordinator.isBusy() || !SettingsCoordinator.mayActivateRuntime(context)))
        ) return false
        val active = VpnController.activeService ?: return false
        val serviceSucceeded = runCatching {
            if (!VpnController.lifecycle.allows(owner)) false
            else if (pause) active.smartStop() && !active.isOperational()
            else active.smartResume() && active.isOperational()
        }.getOrDefault(false)
        if (!VpnController.lifecycle.allows(owner)) return false
        var success = serviceSucceeded
        if (success) {
            val next = if (pause) SessionTransitions.paused(current) else SessionTransitions.running(current)
            val committed = if (pause) true
            else SettingsCoordinator.publishRuntime(context, next, VpnController.options, witnessed = witnessed)
            if (!committed) {
                if (!VpnController.lifecycle.allows(owner)) return false
                val rolledBack = runCatching {
                    if (pause) SettingsCoordinator.mayActivateRuntime(context) && active.smartResume() && active.isOperational()
                    else active.smartStop() && !active.isOperational()
                }.getOrDefault(false)
                if (!rolledBack && VpnController.lifecycle.allows(owner)) stopActiveSessionLocked(context)
                success = false
            } else {
                if (!VpnController.lifecycle.allows(owner)) return false
                VpnController.applySession(context, next)
                Phase4Mark.emit("smart_transition_cause", mapOf("source" to source, "trigger" to trigger))
            }
        }
        return success
    }

    suspend fun resumePausedSessionLocked(
        context: Context,
        current: SessionSnapshot,
        source: PausedResumeSource,
    ): Boolean {
        val version = SettingsCoordinator.currentRuntimeVersion()
        val (protect, witnessed) = SmartPauseController.prepareManualResumeWitness(context, current, source, version)
        return SmartPauseController.commitResume(protect) {
            transitionSmartPauseLocked(
                context = context, current = current, pause = false,
                source = source.name.lowercase(), witnessed = witnessed,
            )
        }
    }

    suspend fun reconfigurePhysical(
        context: Context,
        next: VpnOptions,
        intent: Long,
        owner: LifecycleAccess.Generation,
    ): String {
        val original = VpnController.sessionSnapshot
        val previous = VpnController.options ?: return "VPN options unavailable"
        var touched = false
        fun currentIntent() = VpnController.lifecycle.ownsSettings(intent, owner, touched)
        suspend fun replace(target: VpnOptions) {
            check(currentIntent()) { "Settings superseded by stop/pause" }
            target.getIpv4RouteAddress()
            target.getIpv6RouteAddress()
            check(currentIntent()) { "Settings superseded before handover" }
            touched = true
            check(VpnController.stopPhysicalLocked(context).success) { "VPN stop failed" }
            check(VpnController.lifecycle.detach(owner) { VpnController.detachActiveServiceLocked() }) {
                "Settings superseded during shutdown"
            }
            check(currentIntent()) { "Settings superseded by stop/pause" }
            VpnController.options = target
            val starting = original.copy(state = SessionState.STARTING)
            SmartPauseController.setHandoverStarting(starting)
            VpnController.applySession(context, starting)
            val service = VpnController.startAndAwaitPhysicalService(context, target) ?: error("VPN service unavailable")
            check(currentIntent()) { "Settings superseded by stop/pause" }
            val started = service.start()
            check(started.success) { started.message ?: "VPN start failed" }
            check(currentIntent()) { "Settings superseded by stop/pause" }
            VpnController.applySession(context, original)
        }
        return try {
            replace(next)
            ""
        } catch (error: Exception) {
            withContext(NonCancellable) {
                if (touched && currentIntent()) {
                    runCatching { replace(previous) }.onFailure { restoreError ->
                        if (currentIntent()) rollbackStart(context, ServiceErrorCode.INTERNAL_ERROR, restoreError.message)
                    }
                }
                if (touched && VpnController.activeService == null && !currentIntent()) {
                    VpnController.applySession(context, SessionSnapshot.stopped())
                }
            }
            if (error is CancellationException) throw error
            error.message?.takeIf { it.isNotBlank() } ?: "VPN settings handover failed"
        } finally {
            SmartPauseController.setHandoverStarting(null)
        }
    }

    suspend fun isolateUnconfirmedRuntime(context: Context, receipt: SettingsFence) {
        if (!SettingsCoordinator.settingsGate.ownsRuntimeRepair(receipt, VpnController.sessionSnapshot, VpnController.isStopBlocked)) {
            return
        }
        SettingsCoordinator.settingsGate.isolateSelectionRuntime()
        SettingsCoordinator.discardRuntime()
        val result = VpnController.stopPhysicalLocked(context)
        if (!SettingsCoordinator.settingsGate.ownsRuntimeRepair(receipt, VpnController.sessionSnapshot, VpnController.isStopBlocked)) {
            return
        }
        VpnController.detachActiveServiceLocked()
        VpnController.options = null
        VpnController.applySession(
            context,
            SessionSnapshot.stopped(
                result.errorCode ?: ServiceErrorCode.INTERNAL_ERROR,
                result.message ?: "Runtime activation was not confirmed",
            ),
        )
    }
}
