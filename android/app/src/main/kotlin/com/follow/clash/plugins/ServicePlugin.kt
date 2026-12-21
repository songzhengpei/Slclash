package com.follow.clash.plugins

import com.follow.clash.Service
import com.follow.clash.State
import com.follow.clash.common.Components
import com.follow.clash.common.GlobalState
import com.follow.clash.common.RunTimeProbe
import com.follow.clash.common.Phase4Mark
import com.follow.clash.models.SharedState
import com.follow.clash.common.SessionPresence
import com.follow.clash.service.models.SessionSnapshot
import com.follow.clash.service.models.SessionState
import com.follow.clash.service.UsageAccess
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import com.google.gson.Gson
import com.google.gson.JsonParser
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import java.net.NetworkInterface
import kotlinx.coroutines.CoroutineStart

internal fun withPermissionStatus(payload: String?, missing: Boolean): String? {
    if (!missing || payload == null) return payload
    return runCatching {
        val reply = JsonParser.parseString(payload).asJsonObject
        if (reply.getAsJsonObject("fence")?.get("state")?.asString != SessionState.STOPPED) return payload
        reply.addProperty("vpnPermissionMissing", true)
        reply.toString()
    }.getOrNull()
}

class ServicePlugin : FlutterPlugin, MethodChannel.MethodCallHandler,
    CoroutineScope by CoroutineScope(SupervisorJob() + Dispatchers.Default) {
    private lateinit var flutterMethodChannel: MethodChannel
    private lateinit var applicationContext: Context
    private val pendingCoreInvocations = PendingCoreInvocations()
    @Volatile private var disconnect: ((String) -> Unit)? = null

    override fun onAttachedToEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        applicationContext = flutterPluginBinding.applicationContext
        flutterMethodChannel = MethodChannel(
            flutterPluginBinding.binaryMessenger,
            Components.SERVICE_CHANNEL
        )
        flutterMethodChannel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        disconnect?.let { owner ->
            disconnect = null
            if (Service.onServiceDisconnected === owner) {
                Service.onServiceDisconnected = null
                launch { Service.setEventListener(null, null) }
            }
        }
        pendingCoreInvocations.failAll()
        flutterMethodChannel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) = when (call.method) {
        "init" -> {
            handleInit(result)
        }

        "shutdown" -> {
            handleShutdown(result)
        }

        "invokeAction" -> {
            handleInvokeAction(call, result)
        }

        "getRunTime" -> {
            handleGetRunTime(result)
        }

        "getSessionSnapshot" -> {
            handleGetSessionSnapshot(result)
        }

        "syncState" -> {
            handleSyncState(call, result)
        }

        "stopEpoch" -> result.success(State.currentStopEpoch)
        "start" -> {
            handleStart(result, (call.arguments as? Number)?.toLong() ?: State.currentStopEpoch)
        }
        "freshSettingsFence" -> {
            launch {
                val payload = Service.settings("")
                result.success(withPermissionStatus(payload, State.vpnPermissionMissing))
            }
            Unit
        }
        "conditionalSettingsWrite" -> {
            val previous = State.sharedState
            launch {
                val outcome = runCatching {
                    val raw = requireNotNull(call.arguments<String>())
                    val request = JsonParser.parseString(raw).asJsonObject
                    if (request.get("operation").asString == "sync") {
                        val next = Gson().fromJson(request.get("data").asString, SharedState::class.java)
                        // Synchronous AIDL reply, while the remote still owns
                        // runLock. Never overwrite an intervening app sync.
                        Service.settings(raw) { State.commitSharedState(previous, next) }
                    } else {
                        Service.settings(raw)
                    }
                }.getOrNull()
                result.success(outcome)
            }
            Unit
        }

        "clearTaskRemovalStop" -> {
            handleClearTaskRemovalStop(result)
        }

        "stop" -> {
            handleStop(result)
        }

        "getLocalIpAddresses" -> {
            handleGetLocalIpAddresses(result)
        }

        "smartStop" -> {
            handleSmartStop(result)
        }

        "smartResume" -> {
            handleSmartResume(result)
        }

        "setSmartStopped" -> {
            handleSetSmartStopped(call, result)
        }

        "isSmartStopped" -> {
            handleIsSmartStopped(result)
        }
        "updateSmartPauseConfig" -> handleUpdateSmartPauseConfig(call, result)
        "reevaluateSmartPause" -> handleReevaluateSmartPause(result)
        "hasUsageAccess" -> result.success(UsageAccess.granted(applicationContext))
        "openUsageAccessSettings" -> {
            val opened = runCatching {
                val intent = Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS)
                    .setData(Uri.parse("package:${applicationContext.packageName}"))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                runCatching { applicationContext.startActivity(intent) }.getOrElse {
                    applicationContext.startActivity(Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                }
                true
            }.getOrDefault(false)
            result.success(opened)
        }

        else -> {
            result.notImplemented()
        }
    }

    private fun handleInvokeAction(call: MethodCall, result: MethodChannel.Result) {
        val data = call.arguments as? String ?: return result.success(null)
        // Register before the engine can detach, dispatch Binder work off main.
        launch(start = CoroutineStart.UNDISPATCHED) {
            forwardCoreInvocation(
                invoke = { callback -> Service.invokeAction(data, callback) },
                complete = result::success,
                pending = pendingCoreInvocations,
                timeoutMs = coreDeadlineMillis(data),
            )
        }
    }

    private fun handleShutdown(result: MethodChannel.Result) {
        pendingCoreInvocations.failAll()
        Service.unbind()
        result.success(true)
    }

    private fun handleStart(result: MethodChannel.Result, expectedEpoch: Long) {
        Phase4Mark.emit("vpn_action_requested", mapOf("action" to "start", "source" to "flutter_ui"))
        launch {
            val success = State.handleStartService(expectedEpoch)
            result.success(success)
        }
    }

    private fun handleClearTaskRemovalStop(result: MethodChannel.Result) {
        launch {
            Service.bind()
            result.success(Service.clearTaskRemovalStop())
        }
    }

    private fun handleStop(result: MethodChannel.Result) {
        Phase4Mark.emit("vpn_action_requested", mapOf("action" to "stop", "source" to "flutter_ui"))
        launch(start = CoroutineStart.UNDISPATCHED) {
            result.success(State.stopServiceAndAwait())
        }
    }

    val semaphore = Semaphore(10)

    private fun owns(owner: (String) -> Unit): Boolean =
        disconnect === owner && Service.onServiceDisconnected === owner

    private fun handleSendEvent(owner: (String) -> Unit, value: String?) {
        launch(Dispatchers.Main) {
            semaphore.withPermit {
                if (owns(owner)) flutterMethodChannel.invokeMethod("event", value)
            }
        }
    }

    private fun onServiceDisconnected(owner: (String) -> Unit, message: String) {
        if (!owns(owner)) return
        pendingCoreInvocations.failAll()
        launch(Dispatchers.Main) {
            if (!owns(owner)) return@launch
            launch(Dispatchers.Default) { State.handleSyncState() }
            flutterMethodChannel.invokeMethod("crash", message)
        }
    }

    private fun handleSyncState(call: MethodCall, result: MethodChannel.Result) {
        val data = call.arguments<String>()!!
        State.sharedState = Gson().fromJson(data, SharedState::class.java)
        launch {
            State.syncState()
            result.success("")
        }
    }


    fun handleInit(result: MethodChannel.Result) {
        lateinit var owner: (String) -> Unit
        owner = { message -> onServiceDisconnected(owner, message) }
        disconnect = owner
        Service.onServiceDisconnected = owner
        Service.bind()
        launch {
            val outcome = Service.setEventListener(owner) { handleSendEvent(owner, it) }
            result.success(if (!owns(owner)) null else outcome.fold({ "" }, { it.message }))
        }
    }

    private fun handleGetRunTime(result: MethodChannel.Result) {
        launch {
            val app = GlobalState.application
            val presence = SessionPresence.readValid(
                app,
                "${app.packageName}:remote",
            )
            if (presence != null) {
                State.sessionSnapshot = SessionSnapshot(
                    sessionId = presence.sessionId,
                    state = presence.state,
                    startedAt = presence.startedAt,
                    smartPaused = presence.smartPaused,
                )
                State.runTime =
                    if (presence.state == SessionState.RUNNING) presence.startedAt else 0L
            }
            val remoteAlive =
                presence != null || RunTimeProbe.isRemoteProcessAlive(app)
            val shouldBind =
                RunTimeProbe.shouldBindForRunTime(
                    remoteProcessAlive = remoteAlive,
                    alreadyBound = Service.isBound(),
                    cachedRunTime = State.runTime,
                )
            if (shouldBind) {
                State.handleSyncState()
            }
            result.success(State.runTime)
        }
    }

    private fun handleGetSessionSnapshot(result: MethodChannel.Result) {
        val snapshot = State.sessionSnapshot
        result.success(
            mapOf(
                "sessionId" to snapshot.sessionId,
                "state" to snapshot.state,
                "startedAt" to snapshot.startedAt,
                "smartPaused" to snapshot.smartPaused,
                "lastErrorCode" to snapshot.lastErrorCode,
            )
        )
    }

    private fun handleGetLocalIpAddresses(result: MethodChannel.Result) {
        launch {
            val addresses = mutableListOf<String>()
            try {
                val interfaces = java.util.Collections.list(
                    NetworkInterface.getNetworkInterfaces()
                )
                for (intf in interfaces) {
                    if (intf.isLoopback || !intf.isUp) continue
                    val name = intf.name.lowercase()
                    if (name.startsWith("tun") || name.startsWith("utun") ||
                        name.startsWith("ppp") || name.startsWith("vpn") ||
                        name.startsWith("lo")) continue
                    for (addr in intf.inetAddresses) {
                        if (addr is java.net.Inet4Address && !addr.isLoopbackAddress) {
                            addresses.add(addr.hostAddress ?: "")
                        }
                    }
                }
            } catch (_: Exception) {}
            result.success(addresses)
        }
    }

    private fun handleSmartStop(result: MethodChannel.Result) {
        launch {
            val res = Service.smartStop()
            State.handleSyncState()
            result.success(res != 0L)
        }
    }

    private fun handleSmartResume(result: MethodChannel.Result) {
        launch {
            val res = Service.smartResume()
            State.handleSyncState()
            result.success(res > 0L)
        }
    }

    private fun handleSetSmartStopped(call: MethodCall, result: MethodChannel.Result) {
        launch {
            val value = call.arguments<Boolean>() ?: false
            Service.setSmartStopped(value)
            State.handleSyncState()
            result.success(true)
        }
    }

    private fun handleIsSmartStopped(result: MethodChannel.Result) {
        launch {
            val value = Service.isSmartStopped()
            result.success(value)
        }
    }

    private fun handleUpdateSmartPauseConfig(call: MethodCall, result: MethodChannel.Result) {
        launch {
            val args = call.arguments<Map<String, Any?>>() ?: emptyMap()
            val enabled = args["enabled"] as? Boolean ?: false
            val networks = (args["trustedNetworks"] as? List<*>)?.filterIsInstance<String>() ?: emptyList()
            val closeConnections = args["closeConnections"] as? Boolean ?: true
            val applications = (args["triggerApplications"] as? List<*>)?.filterIsInstance<String>() ?: emptyList()
            result.success(Service.updateSmartPauseConfig(enabled, networks, closeConnections, applications))
        }
    }

    private fun handleReevaluateSmartPause(result: MethodChannel.Result) {
        launch { result.success(Service.reevaluateSmartPause()) }
    }
}
