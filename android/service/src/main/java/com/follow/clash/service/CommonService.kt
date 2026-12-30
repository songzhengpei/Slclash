package com.follow.clash.service

import android.app.Service
import android.content.Intent
import android.os.IBinder
import com.follow.clash.common.GlobalState
import com.follow.clash.service.models.ServiceErrorCode
import com.follow.clash.service.models.ServiceOperationResult
import com.follow.clash.service.models.SessionState
import com.follow.clash.service.modules.NotificationModule
import com.follow.clash.service.modules.SuspendModule
import com.follow.clash.service.modules.moduleLoader
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

class CommonService : Service(), IBaseService, CoroutineScope {

    private val serviceJob = SupervisorJob()
    override val coroutineContext = serviceJob + Dispatchers.Default
    private val lifecycleMutex = Mutex()
    @Volatile
    private var shutdownComplete = false
    @Volatile
    private var operational = false

    private val self: CommonService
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
            GlobalState.log("CommonService foreground start failed: ${it.message}")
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

    override fun onBind(intent: Intent): IBinder? = null

    override suspend fun start(): ServiceOperationResult = lifecycleMutex.withLock {
        startupFailure?.let {
            VpnController.setDesiredSessionActive(this, false, sync = true)
            stopSelf()
            return it
        }
        shutdownComplete = false
        return try {
            loader.load()
            val listeners = startCoreListeners()
            if (!listeners.success) {
                VpnController.setDesiredSessionActive(this, false, sync = true)
                cleanupLocked(stopService = true)
                return@withLock listeners
            }
            operational = true
            ServiceOperationResult.success()
        } catch (e: Exception) {
            GlobalState.log("CommonService start failed: ${e.message}")
            VpnController.setDesiredSessionActive(this, false, sync = true)
            cleanupLocked(stopService = true)
            ServiceOperationResult.failure(ServiceErrorCode.INTERNAL_ERROR, e.message)
        }
    }

    override suspend fun stop(): ServiceOperationResult = shutdown("user_stop")

    override fun isOperational(): Boolean = operational && !shutdownComplete

    private suspend fun shutdown(
        reason: String,
        stopService: Boolean = true,
    ): ServiceOperationResult = withContext(NonCancellable) {
        lifecycleMutex.withLock {
            if (shutdownComplete) return@withLock ServiceOperationResult.success()
            GlobalState.log("CommonService shutdown: $reason")
            val listenersStopped = cleanupLocked(stopService)
            if (listenersStopped) {
                ServiceOperationResult.success()
            } else {
                ServiceOperationResult.failure(ServiceErrorCode.INTERNAL_ERROR, "Core listeners did not stop")
            }
        }
    }

    private suspend fun cleanupLocked(stopService: Boolean, stopListeners: Boolean = true): Boolean {
        var listenersStopped = true
        try {
            operational = false
            if (stopListeners) {
                listenersStopped = runCatching { setCoreListeners(false) }.getOrElse {
                    GlobalState.log("CommonService setCoreListeners(false) failed: ${it.message}")
                    false
                }
                if (!listenersStopped) GlobalState.log("CommonService core listeners did not stop")
            }
        } finally {
            runCatching { loader.unload() }.onFailure {
                GlobalState.log("CommonService loader.unload failed: ${it.message}")
            }
            shutdownComplete = true
            if (stopService) stopSelf()
        }
        return listenersStopped
    }
}
