package com.follow.clash.service

import android.content.Context
import android.os.Build
import android.os.SystemClock
import com.follow.clash.common.GlobalState
import com.follow.clash.core.Core
import com.follow.clash.service.models.NotificationParams
import com.follow.clash.service.models.ServiceErrorCode
import com.follow.clash.service.models.ServiceOperationResult
import com.follow.clash.service.models.SessionSnapshot
import com.follow.clash.service.models.SessionState
import com.follow.clash.service.models.VpnOptions
import com.google.gson.Gson
import com.google.gson.JsonObject
import com.google.gson.JsonParser
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import java.io.File
import java.util.UUID
import java.util.concurrent.atomic.AtomicBoolean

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

/** Single-process owner of settings fences, runtime versions, selection commits, and bounded quickSetup. */
object SettingsCoordinator {
    private const val QUICK_SETUP_TIMEOUT_MS = 30_000L

    private val settingsInstance = UUID.randomUUID().toString()
    internal val settingsGate = SettingsGate()
    private val initialized = AtomicBoolean(false)
    internal val gson = Gson()

    @Volatile private var cachedVersions: RuntimeVersions? = null
    @Volatile internal var activeSetupPayload: QuickSetupPayload? = null
    internal var pendingRuntime: RuntimeCandidate? = null
    internal var rejectedRuntime: Pair<SettingsFence, RuntimeImage>? = null
    internal var preparedStart: SettingsFence? = null
    internal var listenerFailure: SettingsFence? = null

    internal fun versions(context: Context): RuntimeVersions {
        cachedVersions?.let { return it }
        synchronized(this) {
            cachedVersions?.let { return it }
            val app = context.applicationContext
            val created = RuntimeVersions(
                File(app.filesDir.canonicalPath),
                File(app.noBackupFilesDir.canonicalPath, "runtime-versions"),
            ).also { it.recover(null) }
            cachedVersions = created
            return created
        }
    }

    fun ensureInitialized(context: Context = GlobalState.application) {
        val app = context.applicationContext
        if (!initialized.compareAndSet(false, true)) return
        GlobalState.launch {
            VpnController.runLock.withLock {
                versions(app)
                if (settingsGate.claimColdCleanup() && Build.VERSION.SDK_INT >= 26 &&
                    VpnController.sessionSnapshot.state == SessionState.STOPPED &&
                    !restorePending(File(app.filesDir.canonicalPath))
                ) {
                    runCatching {
                        retireProviderCaches(
                            File(app.filesDir.canonicalPath),
                            File(app.noBackupFilesDir.canonicalPath, "runtime-versions"),
                            null,
                        )
                    }
                }
            }
        }
    }

    internal fun onSessionChanged() = settingsGate.sessionChanged()
    internal fun isBusy(): Boolean = settingsGate.busy
    internal fun isManaged(context: Context): Boolean = versions(context).managed
    internal fun currentRuntimeVersion(): String? =
        pendingRuntime?.image?.version ?: activeSetupPayload?.runtimeVersion

    internal fun currentSettings(): SettingsFence? =
        settingsGate.read(VpnController.sessionSnapshot, settingsInstance, VpnController.lifecycle.version)

    internal fun checkSettings(request: SettingsRequest, deadline: Long) {
        check(SystemClock.elapsedRealtime() < deadline)
        check(settingsGate.permits(request, currentSettings(), VpnController.isStopBlocked))
    }

    internal fun admitSettings(context: Context, request: SettingsRequest, deadline: Long) {
        check(!restorePending(File(context.filesDir.canonicalPath)))
        checkSettings(request, deadline)
    }

    internal fun discardRuntime() {
        pendingRuntime?.staged?.delete()
        pendingRuntime = null
        rejectedRuntime = null
        listenerFailure = null
        preparedStart = null
    }

    internal fun mayActivateRuntime(context: Context): Boolean {
        val app = context.applicationContext
        if (restorePending(File(app.filesDir.canonicalPath))) return false
        return versions(app).mayActivate(pendingRuntime?.image, activeSetupPayload, false)
    }

    internal fun verifyStartConfiguration(snapshot: SessionSnapshot, intentVersion: Long): Boolean {
        val receipt = pendingRuntime?.receipt ?: preparedStart
        val prior = settingsGate.read(snapshot, settingsInstance, intentVersion)
        return receipt != null && receipt == prior
    }

    internal fun recordStartListenerFailure(
        context: Context,
        startVersion: Long,
        errorCode: String?,
        cleanupConfirmed: Boolean,
    ) {
        val failed = pendingRuntime ?: return
        val stopped = currentSettings() ?: return
        if (errorCode != ServiceErrorCode.PROXY_LISTENER_START_FAILED) return
        val confirmed = runCatching {
            versions(context).latest(failed.image.profileId, failed.image.owner)
        }.getOrNull() ?: return
        if (permitsListenerRetry(
                failed, stopped, errorCode,
                cleanupConfirmed = cleanupConfirmed && VpnController.sessionSnapshot.lastErrorCode == errorCode,
                stillOwned = VpnController.lifecycle.version == startVersion && !VpnController.isStopBlocked,
                confirmed = confirmed,
            )
        ) {
            listenerFailure = stopped
            rejectedRuntime = stopped to failed.image
        }
    }

    internal fun publishRuntime(
        context: Context,
        next: SessionSnapshot,
        options: VpnOptions?,
        sync: Boolean = false,
        intent: Long = VpnController.lifecycle.version,
        deadline: Long = Long.MAX_VALUE,
        witnessed: ManualResumeBinding? = SmartPauseController.savedManualResume,
    ): Boolean {
        val app = context.applicationContext
        val candidate = pendingRuntime
        if (candidate == null || (candidate.needsSync && !sync)) {
            if (!sync && options?.enable == true) {
                SmartPauseController.onRuntimeCommitted(app, next, next.state, activeSetupPayload?.runtimeVersion, witnessed)
            }
            return !sync
        }
        val owner = VpnController.lifecycle.currentAccess
        val init = JsonObject().apply {
            addProperty("home-dir", app.filesDir.path)
            addProperty("version", Build.VERSION.SDK_INT)
        }
        var setup = candidate.image.payload(init.toString())
        val fence = currentSettings() ?: return false
        fun owned() = currentSettings() == fence && VpnController.lifecycle.version == intent &&
            VpnController.lifecycle.allows(owner) && SystemClock.elapsedRealtime() < deadline
        return runCatching {
            check(options != null)
            candidate.publish(versions(app), fence.configRevision, sync, next.state == SessionState.RUNNING, ::owned) { durable ->
                setup = durable.payload(init.toString())
                SmartPauseController.onRuntimeCommitted(app, next, next.state, durable.version, witnessed)
                true
            }
            activeSetupPayload = setup
            settingsGate.publishSelectionRuntime(candidate.selectionImage)
            discardRuntime()
            true
        }.getOrDefault(false)
    }

    internal fun encodeSettingsReceipt(
        fence: SettingsFence,
        message: String = "",
        outcome: CandidateOutcome? = null,
        degraded: Boolean = outcome?.degraded == true,
        readOptions: Boolean = false,
    ): String = gson.toJson(
        SettingsReceipt(
            fence = fence,
            message = message,
            stage = outcome?.stage,
            rollback = outcome?.rollback,
            listenerFailureRevision = listenerFailure?.takeIf { it == fence }?.configRevision,
            degraded = degraded,
            vpn = if (readOptions) {
                val vpn = VpnController.activeService as? VpnService
                vpnReadback(VpnController.sessionSnapshot, VpnController.options, vpn?.currentReceipt())
            } else null,
        ),
    )

    suspend fun freshSettingsFence(
        includeVpn: Boolean = true,
        context: Context = GlobalState.application,
    ): String? {
        val app = context.applicationContext
        ensureInitialized(app)
        return VpnController.runLock.withLock {
            val fence = currentSettings()?.exposedForRestore(restorePending(File(app.filesDir.canonicalPath)))
                ?: return@withLock null
            encodeSettingsReceipt(fence, readOptions = includeVpn)
        }
    }

    suspend fun submitSettings(
        requestJson: String,
        deadlineMs: Long,
        onCommittedSync: (() -> Boolean)? = null,
        context: Context = GlobalState.application,
    ): String? {
        val app = context.applicationContext
        ensureInitialized(app)
        if (requestJson.isEmpty()) {
            return VpnController.runLock.withLock {
                if (SystemClock.elapsedRealtime() >= deadlineMs) return@withLock null
                val fence = currentSettings()?.exposedForRestore(restorePending(File(app.filesDir.canonicalPath)))
                    ?: return@withLock null
                encodeSettingsReceipt(fence, readOptions = true)
            }
        }
        return runCatching {
            submitSettingsRequest(app, gson.fromJson(requestJson, SettingsRequest::class.java), deadlineMs, onCommittedSync)
        }.getOrNull()
    }

    private suspend fun submitSettingsRequest(
        context: Context,
        request: SettingsRequest,
        deadline: Long,
        onCommittedSync: (() -> Boolean)?,
    ): String? {
        val root = File(context.filesDir.canonicalPath)
        val method = request.operation
        if (method == "prepareRestore") {
            return VpnController.runLock.withLock {
                check(SystemClock.elapsedRealtime() < deadline && restorePending(root))
                val transition = pendingRuntime?.needsSync == true
                check(settingsGate.prepareRestore(request, currentSettings(), File(root, ".restore-pending"), transition))
                VpnController.lifecycle.invalidate()
                val retained = pendingRuntime
                pendingRuntime = null
                discardRuntime()
                val refreshed = checkNotNull(currentSettings())
                pendingRuntime = retained?.copy(receipt = refreshed)
                gson.toJson(SettingsReceipt(refreshed.exposedForRestore(true), "", "restorePrepared", operationId = request.data))
            }
        }
        check(!restorePending(root))
        if (method.isSelectionCommand()) return SettingsRuntimeUpdater.submitSelection(context, request, deadline)
        if (method in setOf("profileSetup", "profileStoppedSync", "profileFallback", "setupConfig", "updateConfig")) {
            val reply = CompletableDeferred<String?>()
            SettingsRuntimeUpdater.applyRuntime(context, request, deadline, reply)
            val waitMs = (deadline - SystemClock.elapsedRealtime()).coerceAtLeast(0L) + 6_000L
            return withTimeoutOrNull(waitMs) { reply.await() }
        }
        return VpnController.runLock.withLock {
            val intent = VpnController.lifecycle.version
            admitSettings(context, request, deadline)
            val pending = requireNotNull(pendingRuntime)
            check(pending.needsSync && pending.receipt == request.expected)
            versions(context).requireSelected(pending.image)
            val message = when (method) {
                "reconfigure" -> VpnController.reconfigurePhysical(
                    context, gson.fromJson(request.data, VpnOptions::class.java), intent, VpnController.lifecycle.currentAccess,
                )
                "sync" -> {
                    val state = JsonParser.parseString(request.data).asJsonObject
                    val params = NotificationParams(
                        title = state.get("currentProfileName").asString,
                        stopText = state.get("stopText").asString,
                        onlyStatisticsProxy = state.get("onlyStatisticsProxy").asBoolean,
                    )
                    checkSettings(request, deadline)
                    check(VpnController.activeService?.isOperational() == true)
                    checkSettings(request, deadline)
                    if (publishRuntime(context, VpnController.sessionSnapshot, VpnController.options, true, intent, deadline)) {
                        VpnController.notificationParamsFlow.value = params
                        ""
                    } else "Runtime version was not committed"
                }
                else -> error("Unknown settings operation")
            }
            val current = currentSettings()
            val owned = current?.state == SessionState.RUNNING &&
                current.sessionId == request.expected.sessionId && intent == VpnController.lifecycle.version &&
                !VpnController.isStopBlocked && SystemClock.elapsedRealtime() < deadline
            if (!owned || current == null) return@withLock null
            if (method == "reconfigure") pendingRuntime = pending.copy(receipt = current)
            if (method == "sync" && message.isEmpty() && onCommittedSync != null && !onCommittedSync()) return@withLock null
            encodeSettingsReceipt(current, message, degraded = pending.image.degraded)
        }
    }

    fun invokeCoreMutation(data: String, callback: (String?) -> Unit) {
        val app = runCatching { GlobalState.application }.getOrNull()
        if (app == null || restorePending(File(app.filesDir.canonicalPath))) {
            callback(null)
            return
        }
        ensureInitialized(app)
        if (!isCoreConfigMutation(data)) {
            Core.invokeAction(data, callback)
            return
        }
        val generation = VpnController.lifecycle.version
        GlobalState.launch {
            VpnController.runLock.withLock {
                val method = runCatching { JsonParser.parseString(data).asJsonObject.get("method").asString }.getOrNull()
                if (restorePending(File(app.filesDir.canonicalPath)) || generation != VpnController.lifecycle.version ||
                    method in setOf("applyCandidate", "selectionCommit") ||
                    (versions(app).managed && method in setOf("setupConfig", "updateConfig", "changeProxy", "unfixProxy")) ||
                    settingsGate.busy
                ) {
                    callback(null)
                    return@withLock
                }
                discardRuntime()
                val ticket = settingsGate.begin()
                try {
                    Core.invokeAction(data) { raw ->
                        GlobalState.launch {
                            VpnController.runLock.withLock { settingsGate.finish(ticket) }
                            callback(raw)
                        }
                    }
                } catch (_: Exception) {
                    settingsGate.finish(ticket)
                    callback(null)
                }
            }
        }
    }

    suspend fun quickSetup(
        initParams: String,
        setupParams: String,
        context: Context = GlobalState.application,
    ): ServiceOperationResult {
        val app = context.applicationContext
        ensureInitialized(app)
        val intent = VpnController.lifecycle.version
        return VpnController.runLock.withLock {
            if (restorePending(File(app.filesDir.canonicalPath)) ||
                intent != VpnController.lifecycle.version ||
                VpnController.sessionSnapshot.state != SessionState.STOPPED
            ) {
                return@withLock ServiceOperationResult.failure(
                    ServiceErrorCode.INTERNAL_ERROR, "Setup superseded or session already active",
                )
            }
            val result = quickSetupAwait(app, QuickSetupPayload(initParams, setupParams))
            if (result.success && intent == VpnController.lifecycle.version) preparedStart = currentSettings()
            result
        }
    }

    /** Bounded quickSetup (STAB-047): never stalls settingsGate or runLock indefinitely. */
    private suspend fun quickSetupAwait(
        context: Context,
        payload: QuickSetupPayload,
    ): ServiceOperationResult = withContext(NonCancellable) {
        if (settingsGate.busy) {
            return@withContext ServiceOperationResult.failure(ServiceErrorCode.INTERNAL_ERROR, "Configuration update pending")
        }
        discardRuntime()
        val resolved = runCatching {
            val id = JsonParser.parseString(payload.initParamsJson).asJsonObject.get("profile-id")?.asLong
            versions(context).prepare(payload, id).also {
                if (it.runtimeVersion == null && it.setupParamsJson != payload.setupParamsJson) {
                    GlobalState.log("Skipped legacy proxy choices without a confirmed configuration identity")
                }
            }
        }.getOrElse {
            return@withContext ServiceOperationResult.failure(ServiceErrorCode.INTERNAL_ERROR, "Confirmed configuration unavailable")
        }
        val ticket = settingsGate.begin()
        try {
            val deferred = CompletableDeferred<String?>()
            try {
                Core.quickSetup(resolved.initParamsJson, resolved.setupWithTicket(ticket)) { response ->
                    deferred.complete(response)
                }
            } catch (e: Throwable) {
                return@withContext ServiceOperationResult.failure(
                    ServiceErrorCode.INTERNAL_ERROR, e.message ?: "Core quick setup threw synchronously",
                )
            }
            val timedOut: Boolean
            val message = withTimeoutOrNull(QUICK_SETUP_TIMEOUT_MS) {
                deferred.await()
            }.also { timedOut = !deferred.isCompleted }
            if (timedOut) {
                return@withContext ServiceOperationResult.failure(ServiceErrorCode.INTERNAL_ERROR, "Core quick setup timed out")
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
}
