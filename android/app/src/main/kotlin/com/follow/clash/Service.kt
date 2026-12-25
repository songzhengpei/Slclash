package com.follow.clash

import android.os.SystemClock
import com.follow.clash.common.GlobalState
import com.follow.clash.common.ServiceDelegate
import com.follow.clash.common.formatString
import com.follow.clash.plugins.CoreInvocation
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import com.follow.clash.common.intent
import com.follow.clash.service.IAckInterface
import com.follow.clash.service.ICallbackInterface
import com.follow.clash.service.IEventInterface
import com.follow.clash.service.IOperationResultInterface
import com.follow.clash.service.IRemoteInterface
import com.follow.clash.service.IResultInterface
import com.follow.clash.service.RemoteService
import com.follow.clash.service.models.NotificationParams
import com.follow.clash.service.models.ServiceErrorCode
import com.follow.clash.service.models.ServiceOperationResult
import com.follow.clash.service.models.SessionSnapshot
import com.follow.clash.service.models.VpnOptions
import com.google.gson.JsonParser
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

internal fun completedCorePayload(chunks: List<ByteArray>): String? =
    chunks.formatString().ifEmpty { null }

// Binder delivery may be successful even when sync was rejected. Preserve
// the rejection receipt so Dart can conditionally compensate with its fence.
internal fun acknowledgeSettingsResult(
    result: ServiceOperationResult,
    commit: () -> Boolean,
): ServiceOperationResult {
    if (!result.success) return result
    val confirmed = runCatching {
        val receipt = JsonParser.parseString(result.message).asJsonObject
        val message = receipt.get("message").asJsonPrimitive
        require(message.isString)
        if (message.asString.isNotEmpty()) return result
        val fence = receipt.get("fence").asJsonObject
        require(fence.get("state").asString == "RUNNING" && fence.get("sessionId").asLong > 0L)
        require(fence.get("epoch").asString.isNotBlank() && fence.get("configRevision").asString.isNotBlank())
        commit()
    }.getOrDefault(false)
    return if (confirmed) result else ServiceOperationResult.failure(
        ServiceErrorCode.INTERNAL_ERROR, "Settings sync superseded",
    )
}

object Service {
    private val delegate by lazy {
        ServiceDelegate<IRemoteInterface>(
            RemoteService::class.intent, ::handleServiceDisconnected
        ) {
            IRemoteInterface.Stub.asInterface(it)
        }
    }

    private val eventBinding = Mutex()
    @Volatile var onServiceDisconnected: ((String) -> Unit)? = null

    private fun handleServiceDisconnected(message: String) {
        onServiceDisconnected?.let {
            it(message)
        }
    }

    fun bind() {
        delegate.bind()
    }

    fun isBound(): Boolean = delegate.serviceState.value?.first != null

    fun getSmartPauseDiagnostics(): String? = runCatching {
        delegate.serviceState.value?.first?.getSmartPauseDiagnostics()
    }.getOrNull()

    fun unbind() {
        delegate.unbind()
    }

    internal suspend fun invokeAction(data: String, call: CoreInvocation): Result<Unit> {
        return delegate.useService {
            if (call.done.isCompleted) return@useService
            it.invokeAction(data, object : ICallbackInterface.Stub() {
                override fun onResult(result: ByteArray?, isSuccess: Boolean, ack: IAckInterface?) {
                    call.receive(result, isSuccess) { ack?.onAck() }
                }
            })
        }
    }

    suspend fun quickSetup(
        initParamsString: String,
        setupParamsString: String,
    ): ServiceOperationResult {
        return delegate.useService {
            awaitOperationResult { callback ->
                it.quickSetup(initParamsString, setupParamsString, callback)
            }
        }.getOrElse {
            ServiceOperationResult.failure(ServiceErrorCode.SERVICE_DISCONNECTED, it.message)
        }
    }

    // Serialise actual listener replacement across engine detach/rebind. An
    // old queued unbind cannot clear a newer owner's event stream.
    suspend fun setEventListener(
        owner: ((String) -> Unit)?,
        cb: ((result: String?) -> Unit)?,
    ): Result<Unit> = eventBinding.withLock {
        if (owner !== onServiceDisconnected) return@withLock Result.success(Unit)
        delegate.useService { remote ->
            if (owner !== onServiceDisconnected) return@useService
            val chunks = EventChunks(GlobalState)
            remote.setEventListener(if (cb == null) null else object : IEventInterface.Stub() {
                override fun onEvent(id: String, data: ByteArray?, isSuccess: Boolean, ack: IAckInterface?) {
                    if (owner !== onServiceDisconnected) return
                    chunks.receive(id, data, isSuccess) { ack?.onAck() }?.let(cb)
                }
            })
        }
    }

    suspend fun updateNotificationParams(
        params: NotificationParams
    ): Result<Unit> {
        return delegate.useService {
            it.updateNotificationParams(params)
        }
    }

    private suspend fun awaitIResultInterface(
        block: (IResultInterface) -> Unit
    ): Long = suspendCancellableCoroutine { continuation ->
        val callback = object : IResultInterface.Stub() {
            override fun onResult(time: Long) {
                if (continuation.isActive) {
                    continuation.resume(time)
                }
            }
        }

        try {
            block(callback)
        } catch (e: Exception) {
            GlobalState.log("awaitIResultInterface $e")
            if (continuation.isActive) {
                continuation.resumeWithException(e)
            }
        }
    }

    private suspend fun awaitOperationResult(
        onAcknowledged: (() -> Boolean)? = null,
        block: (IOperationResultInterface) -> Unit
    ): ServiceOperationResult = suspendCancellableCoroutine { continuation ->
        val callback = object : IOperationResultInterface.Stub() {
            override fun onResult(result: ServiceOperationResult?) {
                if (continuation.isActive) {
                    continuation.resume(
                        when {
                            result == null -> ServiceOperationResult.failure(
                                ServiceErrorCode.INTERNAL_ERROR, "Empty service result",
                            )
                            onAcknowledged != null -> acknowledgeSettingsResult(result, onAcknowledged)
                            else -> result
                        }
                    )
                }
            }
        }
        try {
            block(callback)
        } catch (e: Exception) {
            if (continuation.isActive) continuation.resumeWithException(e)
        }
    }

    suspend fun startService(options: VpnOptions, runTime: Long): ServiceOperationResult {
        return delegate.useService {
            awaitOperationResult { callback ->
                it.startService(options, runTime, callback)
            }
        }.getOrElse {
            ServiceOperationResult.failure(ServiceErrorCode.SERVICE_DISCONNECTED, it.message)
        }
    }
    suspend fun stopService(expectedSessionId: Long): ServiceOperationResult {
        return delegate.useService(timeoutMillis = 12_000L) {
            awaitOperationResult { callback ->
                it.stopSession(expectedSessionId, callback)
            }
        }.getOrElse {
            ServiceOperationResult.failure(ServiceErrorCode.SERVICE_DISCONNECTED, it.message)
        }
    }
    suspend fun settings(request: String, onAcknowledged: (() -> Boolean)? = null): String? {
        val timeout = if (request.isEmpty()) 3_000L else 180_000L
        val deadline = SystemClock.elapsedRealtime() + timeout
        return delegate.useService(timeoutMillis = timeout) {
            awaitOperationResult(onAcknowledged) { callback ->
                it.settings(request, deadline, callback)
            }
        }.getOrNull()?.takeIf { it.success }?.message
    }
    suspend fun clearTaskRemovalStop(): Boolean {
        return delegate.useService {
            it.clearTaskRemovalStop()
            true
        }.getOrDefault(false)
    }
    suspend fun getRunTime(): Long {
        return delegate.useService {
            it.runTime
        }.getOrNull() ?: 0L
    }

    suspend fun getSessionSnapshot(): Result<SessionSnapshot> {
        val first = delegate.useService { it.sessionSnapshot }
        if (first.isSuccess) return first
        delegate.bind()
        return delegate.useService(timeoutMillis = 8_000L) { it.sessionSnapshot }
    }

    suspend fun smartStop(): Long {
        return delegate.useService {
            awaitIResultInterface { callback ->
                it.smartStop(callback)
            }
        }.getOrNull() ?: 0L
    }

    suspend fun smartResume(target: SessionSnapshot): Long {
        return delegate.useService {
            awaitIResultInterface { callback ->
                it.smartResume(target.sessionId, target.startedAt, callback)
            }
        }.getOrNull() ?: 0L
    }

    suspend fun setSmartStopped(value: Boolean) {
        delegate.useService {
            it.isSmartStopped = value
        }
    }

    suspend fun isSmartStopped(): Boolean {
        return delegate.useService {
            it.isSmartStopped
        }.getOrNull() ?: false
    }

    suspend fun updateSmartPauseConfig(
        enabled: Boolean,
        trustedNetworks: List<String>,
        closeConnections: Boolean,
        triggerApplications: List<String>,
    ): Boolean = delegate.useService {
        it.updateSmartPauseConfig(enabled, trustedNetworks, closeConnections, triggerApplications)
        true
    }.getOrDefault(false)

    suspend fun reevaluateSmartPause(): Boolean = delegate.useService {
        awaitIResultInterface { callback -> it.reevaluateSmartPause(callback) } > 0L
    }.getOrDefault(false)
}
