package com.follow.clash.plugins

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.SystemClock
import android.provider.Settings
import com.follow.clash.SessionCommandHandler
import com.follow.clash.common.Components
import com.follow.clash.common.GlobalState
import com.follow.clash.common.Phase4Mark
import com.follow.clash.core.Core
import com.follow.clash.models.SharedState
import com.follow.clash.service.SettingsCoordinator
import com.follow.clash.service.SmartPauseController
import com.follow.clash.service.UsageAccess
import com.follow.clash.service.VpnController
import com.follow.clash.service.models.SessionState
import com.google.gson.Gson
import com.google.gson.JsonParser
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineExceptionHandler
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import java.net.NetworkInterface
import java.util.concurrent.atomic.AtomicReference

class ServicePlugin : FlutterPlugin, MethodChannel.MethodCallHandler,
    CoroutineScope by CoroutineScope(
        SupervisorJob() + Dispatchers.Default + CoroutineExceptionHandler { _, error ->
            GlobalState.log("ServicePlugin coroutine error: ${error.message}")
        }
    ) {
    private lateinit var flutterMethodChannel: MethodChannel
    private lateinit var applicationContext: Context
    private val pendingCoreInvocations = PendingCoreInvocations()
    private val semaphore = Semaphore(10)
    @Volatile private var eventOwner: Any? = null
    @Volatile private var attached = false

    companion object {
        private val activeEventOwner = AtomicReference<Any?>(null)
    }

    override fun onAttachedToEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        applicationContext = flutterPluginBinding.applicationContext
        VpnController.ensureInitialized(applicationContext)
        attached = true
        flutterMethodChannel = MethodChannel(
            flutterPluginBinding.binaryMessenger,
            Components.SERVICE_CHANNEL,
        )
        flutterMethodChannel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        attached = false
        clearEventListener()
        pendingCoreInvocations.failAll()
        flutterMethodChannel.setMethodCallHandler(null)
        cancel()
    }

    private fun clearEventListener() {
        val owner = eventOwner
        eventOwner = null
        if (owner != null && activeEventOwner.compareAndSet(owner, null)) {
            runCatching { Core.callSetEventListener(null) }
        }
    }

    override fun onMethodCall(call: MethodCall, rawResult: MethodChannel.Result) {
        val result = MainThreadResult(rawResult)
        when (call.method) {
            "init" -> handleInit(result)
            "shutdown" -> handleShutdown(result)
            "invokeAction" -> handleInvokeAction(call, result)
            "getRunTime" -> handleGetRunTime(result)
            "getSmartPauseDiagnostics" -> {
                launch { result.success(SmartPauseController.getDiagnostics()) }
                Unit
            }
            "getSessionSnapshot" -> handleGetSessionSnapshot(result)
            "syncState" -> handleSyncState(call, result)
            "stopEpoch" -> result.success(VpnController.stopEpoch.get())
            "start" -> handleStart(
                result,
                (call.arguments as? Number)?.toLong() ?: VpnController.stopEpoch.get(),
            )
            "freshSettingsFence" -> {
                launch { result.success(SettingsCoordinator.freshSettingsFence(context = applicationContext)) }
                Unit
            }
            "conditionalSettingsWrite" -> handleConditionalSettingsWrite(call, result)
            "clearTaskRemovalStop" -> result.success(true)
            "stop" -> handleStop(result)
            "getLocalIpAddresses" -> handleGetLocalIpAddresses(result)
            "smartStop" -> handleSmartStop(result)
            "smartResume" -> handleSmartResume(result, manual = call.arguments == true)
            "setSmartStopped" -> handleSetSmartStopped(call, result)
            "isSmartStopped" -> handleIsSmartStopped(result)
            "updateSmartPauseConfig" -> handleUpdateSmartPauseConfig(call, result)
            "reevaluateSmartPause" -> handleReevaluateSmartPause(result)
            "hasUsageAccess" -> result.success(UsageAccess.granted(applicationContext))
            "openUsageAccessSettings" -> {
                val opened = runCatching {
                    val intent = Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS)
                        .setData(Uri.parse("package:${applicationContext.packageName}"))
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    runCatching { applicationContext.startActivity(intent) }.getOrElse {
                        applicationContext.startActivity(
                            Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS)
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                        )
                    }
                    true
                }.getOrDefault(false)
                result.success(opened)
            }
            else -> result.notImplemented()
        }
    }

    private fun handleInvokeAction(call: MethodCall, result: MethodChannel.Result) {
        val data = call.arguments as? String ?: return result.success(null)
        launch(start = CoroutineStart.UNDISPATCHED) {
            forwardCoreInvocation(
                invoke = { callback ->
                    runCatching { SettingsCoordinator.invokeCoreMutation(data, callback) }
                },
                complete = result::success,
                pending = pendingCoreInvocations,
                timeoutMs = coreDeadlineMillis(data),
            )
        }
    }

    private fun handleShutdown(result: MethodChannel.Result) {
        clearEventListener()
        pendingCoreInvocations.failAll()
        result.success(true)
    }

    private fun handleStart(result: MethodChannel.Result, expectedEpoch: Long) {
        Phase4Mark.emit("vpn_action_requested", mapOf("action" to "start", "source" to "flutter_ui"))
        GlobalState.launch {
            val success = SessionCommandHandler.handleStartService(expectedEpoch)
            if (attached) runCatching { result.success(success) }
        }
    }

    private fun handleStop(result: MethodChannel.Result) {
        Phase4Mark.emit("vpn_action_requested", mapOf("action" to "stop", "source" to "flutter_ui"))
        GlobalState.launch(start = CoroutineStart.UNDISPATCHED) {
            val stopped = SessionCommandHandler.stopServiceAndAwait()
            if (attached) runCatching { result.success(stopped) }
        }
    }

    private fun handleConditionalSettingsWrite(call: MethodCall, result: MethodChannel.Result) {
        val previous = SessionCommandHandler.sharedState
        GlobalState.launch {
            val outcome = runCatching {
                val raw = requireNotNull(call.arguments as? String)
                val deadline = SystemClock.elapsedRealtime() + 180_000L
                val request = JsonParser.parseString(raw).asJsonObject
                if (request.get("operation").asString == "sync") {
                    val next = checkNotNull(
                        Gson().fromJson(request.get("data").asString, SharedState::class.java),
                    )
                    SettingsCoordinator.submitSettings(
                        requestJson = raw,
                        deadlineMs = deadline,
                        onCommittedSync = { SessionCommandHandler.commitSharedState(previous, next) },
                        context = applicationContext,
                    )
                } else {
                    SettingsCoordinator.submitSettings(
                        requestJson = raw,
                        deadlineMs = deadline,
                        context = applicationContext,
                    )
                }
            }.getOrNull()
            if (attached) runCatching { result.success(outcome) }
        }
    }

    private fun handleSendEvent(owner: Any, value: String?) {
        if (eventOwner !== owner || activeEventOwner.get() !== owner) return
        launch(Dispatchers.Main) {
            semaphore.withPermit {
                if (attached && eventOwner === owner && activeEventOwner.get() === owner) {
                    flutterMethodChannel.invokeMethod("event", value)
                }
            }
        }
    }

    private fun handleSyncState(call: MethodCall, result: MethodChannel.Result) {
        val data = call.arguments as? String
        if (data.isNullOrEmpty()) {
            GlobalState.log("ServicePlugin syncState received empty payload")
            result.success(null)
            return
        }
        val outcome = runCatching {
            val next = checkNotNull(Gson().fromJson(data, SharedState::class.java))
            SessionCommandHandler.sharedState = next
            SessionCommandHandler.syncNotificationParams()
            ""
        }.onFailure { error ->
            GlobalState.log("ServicePlugin syncState failed: ${error.javaClass.simpleName}: ${error.message}")
        }.getOrNull()
        result.success(outcome)
    }

    fun handleInit(result: MethodChannel.Result) {
        val owner = Any()
        eventOwner = owner
        activeEventOwner.set(owner)
        launch {
            if (eventOwner !== owner || activeEventOwner.get() !== owner) {
                GlobalState.log("ServicePlugin handleInit superseded before setEventListener")
                result.success(null)
                return@launch
            }
            val outcome = runCatching {
                Core.callSetEventListener { handleSendEvent(owner, it) }
            }.onFailure { error ->
                GlobalState.log("ServicePlugin handleInit failed: ${error.javaClass.simpleName}: ${error.message}")
            }
            if (eventOwner !== owner || activeEventOwner.get() !== owner) {
                GlobalState.log("ServicePlugin handleInit superseded after setEventListener")
                if (outcome.isSuccess && activeEventOwner.compareAndSet(owner, null)) {
                    runCatching { Core.callSetEventListener(null) }
                }
                result.success(null)
            } else {
                result.success(outcome.fold({ "" }, { it.message ?: "Event listener setup failed" }))
            }
        }
    }

    private fun handleGetRunTime(result: MethodChannel.Result) {
        val snapshot = VpnController.sessionSnapshot
        val runTime = if (snapshot.state == SessionState.RUNNING) snapshot.startedAt else 0L
        result.success(runTime)
    }

    private fun handleGetSessionSnapshot(result: MethodChannel.Result) {
        val snapshot = VpnController.sessionSnapshot
        result.success(
            mapOf(
                "sessionId" to snapshot.sessionId,
                "state" to snapshot.state,
                "startedAt" to snapshot.startedAt,
                "smartPaused" to snapshot.smartPaused,
                "lastErrorCode" to snapshot.lastErrorCode,
            ),
        )
    }

    private fun handleGetLocalIpAddresses(result: MethodChannel.Result) {
        launch {
            val addresses = mutableListOf<String>()
            try {
                val interfaces = java.util.Collections.list(
                    NetworkInterface.getNetworkInterfaces(),
                )
                for (intf in interfaces) {
                    if (intf.isLoopback || !intf.isUp) continue
                    val name = intf.name.lowercase()
                    if (name.startsWith("tun") || name.startsWith("utun") ||
                        name.startsWith("ppp") || name.startsWith("vpn") ||
                        name.startsWith("lo")
                    ) continue
                    for (addr in intf.inetAddresses) {
                        if (addr is java.net.Inet4Address && !addr.isLoopbackAddress) {
                            addresses.add(addr.hostAddress ?: "")
                        }
                    }
                }
            } catch (_: Exception) {
            }
            result.success(addresses)
        }
    }

    private fun handleSmartStop(result: MethodChannel.Result) {
        GlobalState.launch {
            val stopped = VpnController.smartStop(applicationContext)
            if (attached) runCatching { result.success(stopped) }
        }
    }

    private fun handleSmartResume(result: MethodChannel.Result, manual: Boolean) {
        val epoch = VpnController.stopEpoch.get()
        GlobalState.launch {
            val resumed = if (manual) {
                SessionCommandHandler.handleManualResume(epoch)
            } else {
                val target = VpnController.sessionSnapshot
                VpnController.smartResume(
                    target.sessionId,
                    target.startedAt,
                    applicationContext,
                ) > 0L
            }
            if (attached) runCatching { result.success(resumed) }
        }
    }

    private fun handleSetSmartStopped(call: MethodCall, result: MethodChannel.Result) {
        val value = call.arguments as? Boolean ?: false
        if (VpnController.sessionSnapshot.smartPaused != value) {
            GlobalState.log("Ignoring stale smart-pause flag; physical service state is authoritative")
        }
        result.success(true)
    }

    private fun handleIsSmartStopped(result: MethodChannel.Result) {
        result.success(VpnController.sessionSnapshot.smartPaused)
    }

    private fun handleUpdateSmartPauseConfig(call: MethodCall, result: MethodChannel.Result) {
        launch {
            val args = call.arguments as? Map<*, *> ?: emptyMap<Any?, Any?>()
            val enabled = args["enabled"] as? Boolean ?: false
            val networks = (args["trustedNetworks"] as? List<*>)?.filterIsInstance<String>() ?: emptyList()
            val closeConnections = args["closeConnections"] as? Boolean ?: true
            val applications = (args["triggerApplications"] as? List<*>)?.filterIsInstance<String>() ?: emptyList()
            val updated = runCatching {
                SmartPauseController.updateConfig(
                    enabled,
                    networks,
                    closeConnections,
                    applications,
                    applicationContext,
                )
                true
            }.getOrDefault(false)
            result.success(updated)
        }
    }

    private fun handleReevaluateSmartPause(result: MethodChannel.Result) {
        launch { result.success(SmartPauseController.reevaluate(applicationContext)) }
    }
}
