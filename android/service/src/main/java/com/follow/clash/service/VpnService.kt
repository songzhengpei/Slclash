package com.follow.clash.service

import android.content.ComponentCallbacks2
import android.content.Intent
import android.net.ConnectivityManager
import android.net.ProxyInfo
import android.os.Build
import android.os.IBinder
import android.os.Process
import android.os.SystemClock
import android.os.UserManager
import androidx.core.content.getSystemService
import com.follow.clash.common.GlobalState
import com.follow.clash.common.Phase4Mark
import com.follow.clash.common.ServiceLabels
import com.follow.clash.core.Core
import com.follow.clash.service.models.ServiceErrorCode
import com.follow.clash.service.models.ServiceOperationResult
import com.follow.clash.service.models.SessionSnapshot
import com.follow.clash.service.models.SessionState
import com.follow.clash.service.models.VpnOptions
import com.follow.clash.service.modules.NotificationModule
import com.follow.clash.service.modules.SuspendModule
import com.follow.clash.service.modules.moduleLoader
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import java.net.InetSocketAddress
import java.util.LinkedHashMap
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong
import android.net.VpnService as SystemVpnService

internal object CoreMemoryTrimmer {
    private const val COOLDOWN_MS = 30_000L
    private val inFlight = AtomicBoolean(false)
    private val lastRunAt = AtomicLong(Long.MIN_VALUE)

    @Suppress("DEPRECATION")
    fun shouldTrim(level: Int): Boolean =
        level >= ComponentCallbacks2.TRIM_MEMORY_BACKGROUND ||
            level == ComponentCallbacks2.TRIM_MEMORY_RUNNING_CRITICAL

    fun requestForceGc() {
        val now = SystemClock.elapsedRealtime()
        val last = lastRunAt.get()
        if (last != Long.MIN_VALUE && now - last < COOLDOWN_MS) return
        if (!inFlight.compareAndSet(false, true)) return
        val scheduled = runCatching {
            GlobalState.launch(Dispatchers.Default) {
                try {
                    Core.forceGC()
                } finally {
                    lastRunAt.set(SystemClock.elapsedRealtime())
                    inFlight.set(false)
                }
            }
        }.isSuccess
        if (!scheduled) inFlight.set(false)
    }
}

internal fun shouldStopRevokedSession(
    revokedSessionId: Long,
    current: SessionSnapshot,
): Boolean =
    revokedSessionId != 0L &&
        current.sessionId == revokedSessionId &&
        current.state != SessionState.STOPPED

internal fun ownsRevokedSession(
    service: IBaseService,
    bound: IBaseService?,
    sessionId: Long,
    current: SessionSnapshot,
): Boolean = bound === service && shouldStopRevokedSession(sessionId, current)

class VpnService : SystemVpnService(), IBaseService, CoroutineScope {

    private val serviceJob = SupervisorJob()
    override val coroutineContext = serviceJob + Dispatchers.Default
    private val lifecycleMutex = Mutex()
    @Volatile
    private var shutdownComplete = false
    @Volatile
    private var tunEstablished = false

    @Volatile private var establishedReceipt: VpnReceipt? = null

    internal fun currentReceipt(): VpnReceipt? = establishedReceipt?.takeIf { isOperational() }

    private val self: VpnService
        get() = this

    private val loader = moduleLoader {
        install(NotificationModule(self))
        install(SuspendModule(self))
    }

    @Volatile
    private var startupFailure: ServiceOperationResult? = null

    private fun ensureForegroundLoading() {
        startupFailure = runCatching {
            NotificationModule.showLoadingNotification(this)
            null
        }.getOrElse {
            GlobalState.log("VpnService foreground start failed: ${it.message}")
            ServiceOperationResult.failure(ServiceErrorCode.FOREGROUND_SERVICE_FAILED, it.message)
        }
    }

    override fun onCreate() {
        super.onCreate()
        ensureForegroundLoading()
        handleCreate()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (!isOperational()) {
            ensureForegroundLoading()
        }
        val decision = decideStartCommand(
            hasIntent = intent != null,
            operational = isOperational(),
            sessionState = VpnController.sessionSnapshot.state,
            desiredSessionActive = VpnController.isDesiredSessionActive(this),
            hasStickyHandler = VpnController.stickyRestartHandler != null,
        )
        return when (decision) {
            StartCommandDecision.STOP_SELF -> {
                stopSelfResult(startId)
                START_NOT_STICKY
            }
            StartCommandDecision.STICKY_RESTART -> {
                shutdownComplete = false
                if (VpnController.activeService !== this) {
                    handleCreate()
                }
                VpnController.requestStickyRestart()
                START_STICKY
            }
            StartCommandDecision.KEEP_RUNNING -> {
                if (VpnController.activeService !== this) {
                    shutdownComplete = false
                    handleCreate()
                }
                START_STICKY
            }
        }
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        VpnController.onTaskRemoved(this)
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        if (!shutdownComplete) {
            val cleanup = GlobalState.async(Dispatchers.IO) {
                lifecycleMutex.withLock {
                    if (!shutdownComplete) cleanupLocked(stopService = false, stopListeners = false)
                }
            }
            runBlocking {
                withTimeoutOrNull(1_500L) { cleanup.await() }
            }
        }
        serviceJob.cancel()
        handleDestroy()
        super.onDestroy()
    }

    override fun onRevoke() {
        tunEstablished = false
        establishedReceipt = null
        VpnController.onVpnRevoked(this)
        super.onRevoke()
    }

    private val connectivity by lazy {
        getSystemService<ConnectivityManager>()
    }

    private fun hasAssociatedUserProfiles(): Boolean? =
        runCatching {
            val currentUser = Process.myUserHandle()
            getSystemService<UserManager>()
                ?.userProfiles
                ?.any { it != currentUser }
        }.getOrNull()

    private val uidPageNameMap = object : LinkedHashMap<Int, String>(128, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<Int, String>?): Boolean {
            return size > 256
        }
    }

    private fun clearResolverCache() {
        synchronized(uidPageNameMap) {
            uidPageNameMap.clear()
        }
    }

    private fun getPackageNameForUid(uid: Int): String {
        if (uid < 0) return ""
        synchronized(uidPageNameMap) {
            uidPageNameMap[uid]?.let { return it }
            val packageName = runCatching {
                packageManager?.getPackagesForUid(uid)?.firstOrNull()
            }.getOrNull() ?: ""
            if (packageName.isNotEmpty()) {
                uidPageNameMap[uid] = packageName
            }
            return packageName
        }
    }

    private fun resolverProcess(
        protocol: Int,
        source: InetSocketAddress,
        target: InetSocketAddress,
        uid: Int,
    ): String {
        val nextUid = if (
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
            source.address != null &&
            target.address != null
        ) {
            runCatching {
                connectivity?.getConnectionOwnerUid(protocol, source, target) ?: -1
            }.getOrElse {
                GlobalState.log("Resolve process fallback: ${it.message}")
                uid
            }
        } else {
            uid
        }
        if (nextUid == -1) {
            return ""
        }
        return getPackageNameForUid(nextUid)
    }

    fun applyUnderlyingNetworkMode(mode: UnderlyingNetworkMode) {
        if (!tunEstablished || shutdownComplete) return
        runCatching {
            setUnderlyingNetworks(mode.toNetworkArray())
        }.onFailure { error ->
            GlobalState.log("Failed to set underlying networks $mode: ${error.message}")
        }
    }

    override fun onLowMemory() {
        CoreMemoryTrimmer.requestForceGc()
        super.onLowMemory()
    }

    override fun onTrimMemory(level: Int) {
        if (CoreMemoryTrimmer.shouldTrim(level)) {
            CoreMemoryTrimmer.requestForceGc()
        }
        super.onTrimMemory(level)
    }

    override fun onBind(intent: Intent): IBinder? =
        if (intent.action == SystemVpnService.SERVICE_INTERFACE) super.onBind(intent) else null

    private fun handleStart(options: VpnOptions) {
        Phase4Mark.emit("vpn_tun_observed", mapOf("phase" to "handle_start_begin", "tun_present" to tunEstablished))
        Phase4Mark.emit("vpn_tun_observed", mapOf("phase" to "establish_begin", "tun_present" to false))
        establishedReceipt = null
        NetworkObserver.ensureStarted(this)
        val initialMode = NetworkObserver.underlyingMode
        val attempt = VpnReceipt.Attempt(VpnController.sessionSnapshot, options)
        val plan = attempt.plan
        val proxy: HttpProxyBranch
        val fd = with(Builder()) {
            plan.addresses.forEach { addAddress(it.address, it.prefixLength) }
            plan.routes.forEach { addRoute(it.address, it.prefixLength) }
            plan.dnsServers.forEach { addDnsServer(it) }
            setMtu(plan.mtu)
            attempt.applyApplications(
                packageName,
                allow = { addAllowedApplication(it) },
                reject = { addDisallowedApplication(it) },
            )
            setSession(ServiceLabels.brand)
            setBlocking(false)
            if (Build.VERSION.SDK_INT >= 29) setMetered(false)
            if (options.allowBypass) allowBypass()
            proxy = proxyBranch(options.systemProxy, Build.VERSION.SDK_INT, ::hasAssociatedUserProfiles)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && proxy == HttpProxyBranch.ATTACHED) {
                setHttpProxy(ProxyInfo.buildDirectProxy("127.0.0.1", options.port, options.bypassDomain))
            }
            runCatching { setUnderlyingNetworks(initialMode.toNetworkArray()) }
            Phase4Mark.emit("vpn_tun_observed", mapOf("phase" to "builder_establish_begin"))
            check(!VpnController.isStopBlocked) { "VPN start superseded by stop" }
            establish()?.detachFd() ?: throw NullPointerException("Establish VPN rejected by system")
        }
        Phase4Mark.emit("vpn_tun_observed", mapOf("phase" to "establish_complete", "fd_valid" to (fd >= 0)))
        val started = Core.startTun(
            fd,
            protectSocket = this::protect,
            bindHomeSocket = { socket, key -> protect(socket) && HomeWifi.bind(this, socket, key) },
            resolverProcess = this::resolverProcess,
            plan.stack,
            plan.address,
            plan.dns,
        )
        Phase4Mark.emit("vpn_tun_observed", mapOf("phase" to "core_start_result", "tun_present" to started))
        if (!started) {
            Core.stopTun()
            throw ServiceStartException(ServiceErrorCode.TUN_START_FAILED, "Native TUN listener failed to start")
        }
        check(!VpnController.isStopBlocked) { "VPN start superseded by stop" }
        establishedReceipt = attempt.confirmed(proxy, fd, started)
        tunEstablished = true
        applyUnderlyingNetworkMode(NetworkObserver.underlyingMode)
        Phase4Mark.emit("vpn_tun_observed", mapOf("phase" to "tun_operational", "tun_present" to true))
    }

    override suspend fun start(): ServiceOperationResult = lifecycleMutex.withLock {
        startupFailure?.let {
            VpnController.setDesiredSessionActive(this, false, sync = true)
            stopSelf()
            return it
        }
        shutdownComplete = false
        return try {
            loader.load()
            val options = VpnController.options ?: throw IllegalStateException("VPN options is null")
            val listeners = startCoreListeners()
            if (!listeners.success) {
                throw ServiceStartException(ServiceErrorCode.PROXY_LISTENER_START_FAILED, listeners.message)
            }
            handleStart(options)
            ServiceOperationResult.success()
        } catch (e: ServiceStartException) {
            GlobalState.log("VpnService start failed: ${e.message}")
            VpnController.setDesiredSessionActive(this, false, sync = true)
            cleanupLocked(stopService = true)
            ServiceOperationResult.failure(e.errorCode, e.message)
        } catch (e: Exception) {
            GlobalState.log("VpnService start failed: ${e.message}")
            VpnController.setDesiredSessionActive(this, false, sync = true)
            cleanupLocked(stopService = true)
            ServiceOperationResult.failure(
                if (e is NullPointerException && e.message == "Establish VPN rejected by system") {
                    ServiceErrorCode.VPN_ESTABLISH_FAILED
                } else {
                    ServiceErrorCode.INTERNAL_ERROR
                },
                e.message,
            )
        }
    }

    override suspend fun stop(): ServiceOperationResult = shutdown("user_stop")

    override fun isOperational(): Boolean = tunEstablished && !shutdownComplete

    override suspend fun smartStop(): Boolean = lifecycleMutex.withLock {
        Phase4Mark.emit("vpn_tun_observed", mapOf("phase" to "smart_stop_begin", "shutdown_complete" to shutdownComplete))
        if (shutdownComplete) return@withLock false
        if (!tunEstablished && VpnController.sessionSnapshot.state == SessionState.STARTING) {
            loader.load()
            return@withLock stopListenersForSmartPause()
        }
        if (!tunEstablished) return@withLock false
        if (!stopListenersForSmartPause()) return@withLock false
        Phase4Mark.emit("smart_pause_stop_stage", mapOf("stage" to "resolver_cache", "phase" to "begin"))
        clearResolverCache()
        Phase4Mark.emit("smart_pause_stop_stage", mapOf("stage" to "resolver_cache", "phase" to "complete"))
        Phase4Mark.emit("smart_pause_stop_stage", mapOf("stage" to "tun", "phase" to "begin"))
        Core.stopTun()
        Phase4Mark.emit("smart_pause_stop_stage", mapOf("stage" to "tun", "phase" to "complete"))
        tunEstablished = false
        establishedReceipt = null
        Phase4Mark.emit("vpn_tun_observed", mapOf("phase" to "smart_stop_complete", "tun_present" to false))
        true
    }

    private suspend fun stopListenersForSmartPause(): Boolean {
        Phase4Mark.emit("smart_pause_stop_stage", mapOf("stage" to "listeners", "phase" to "begin"))
        val stopped = setCoreListeners(false)
        Phase4Mark.emit("smart_pause_stop_stage", mapOf("stage" to "listeners", "phase" to "complete", "result" to stopped))
        return stopped
    }

    override suspend fun smartResume(): Boolean = lifecycleMutex.withLock {
        Phase4Mark.emit("vpn_tun_observed", mapOf("phase" to "smart_resume_begin", "shutdown_complete" to shutdownComplete))
        if (shutdownComplete) return@withLock false
        return@withLock try {
            VpnController.options?.let {
                loader.load()
                val listeners = startCoreListeners()
                check(listeners.success) { listeners.message ?: "Core listeners did not resume" }
                handleStart(it)
                Phase4Mark.emit("vpn_tun_observed", mapOf("phase" to "smart_resume_complete", "tun_present" to true))
                true
            } ?: false
        } catch (e: Exception) {
            Core.stopTun()
            tunEstablished = false
            establishedReceipt = null
            setCoreListeners(false)
            GlobalState.log("VpnService smartResume failed: ${e.message}")
            Phase4Mark.emit(
                "vpn_tun_observed",
                mapOf("phase" to "smart_resume_failed", "tun_present" to false, "error" to e.javaClass.simpleName),
            )
            false
        }
    }

    private suspend fun shutdown(
        reason: String,
        stopService: Boolean = true,
    ): ServiceOperationResult = withContext(NonCancellable) {
        lifecycleMutex.withLock {
            if (shutdownComplete) return@withLock ServiceOperationResult.success()
            GlobalState.log("VpnService shutdown: $reason")
            val listenersStopped = cleanupLocked(stopService)
            if (listenersStopped) {
                ServiceOperationResult.success()
            } else {
                ServiceOperationResult.failure(
                    ServiceErrorCode.INTERNAL_ERROR,
                    "Core listeners did not stop",
                )
            }
        }
    }

    private suspend fun cleanupLocked(stopService: Boolean, stopListeners: Boolean = true): Boolean {
        var listenersStopped = true
        try {
            Phase4Mark.emit("vpn_tun_observed", mapOf("phase" to "stop_begin"))
            tunEstablished = false
            establishedReceipt = null
            runCatching { Core.stopTun() }.onFailure {
                GlobalState.log("VpnService Core.stopTun failed: ${it.message}")
            }
            Phase4Mark.emit("vpn_tun_observed", mapOf("phase" to "stop_complete", "tun_present" to false))
            if (stopListeners) {
                listenersStopped = runCatching { setCoreListeners(false) }.getOrElse {
                    GlobalState.log("VpnService setCoreListeners(false) failed: ${it.message}")
                    false
                }
                if (!listenersStopped) {
                    GlobalState.log("VpnService core listeners did not stop")
                }
            }
        } finally {
            runCatching { loader.unload() }.onFailure {
                GlobalState.log("VpnService loader.unload failed: ${it.message}")
            }
            clearResolverCache()
            shutdownComplete = true
            if (stopService) stopSelf()
        }
        return listenersStopped
    }
}

private class ServiceStartException(
    val errorCode: String,
    message: String?,
) : Exception(message)
