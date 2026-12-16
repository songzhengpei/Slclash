package com.follow.clash

import android.os.SystemClock
import com.follow.clash.common.GlobalState
import com.follow.clash.common.ServiceDelegate
import com.follow.clash.common.formatString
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

    var onServiceDisconnected: ((String) -> Unit)? = null

    private fun handleServiceDisconnected(message: String) {
        onServiceDisconnected?.let {
            it(message)
        }
    }

    fun bind() {
        delegate.bind()
    }

    fun isBound(): Boolean = delegate.serviceState.value?.first != null

    fun unbind() {
        delegate.unbind()
    }

    suspend fun invokeAction(data: String, cb: ((result: String?) -> Unit)?): Result<Unit> {
        val res = mutableListOf<ByteArray>()
        return delegate.useService {
            it.invokeAction(
                data, object : ICallbackInterface.Stub() {
                    override fun onResult(
                        result: ByteArray?, isSuccess: Boolean, ack: IAckInterface?
                    ) {
                        res.add(result ?: byteArrayOf())
                        ack?.onAck()
                        if (isSuccess) {
                            cb?.let { cb ->
                                cb(completedCorePayload(res))
                            }
                        }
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

    suspend fun setEventListener(
        cb: ((result: String?) -> Unit)?
    ): Result<Unit> {
        val results = HashMap<String, MutableList<ByteArray>>()
        return delegate.useService {
            it.setEventListener(
                when (cb != null) {
                    true -> object : IEventInterface.Stub() {
                        override fun onEvent(
                            id: String, data: ByteArray?, isSuccess: Boolean, ack: IAckInterface?
                        ) {
                            if (results[id] == null) {
                                results[id] = mutableListOf()
                            }
                            results[id]?.add(data ?: byteArrayOf())
                            ack?.onAck()
                            if (isSuccess) {
                                cb(results[id]?.formatString())
                                results.remove(id)
                            }
                        }
                    }

                    false -> null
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

    suspend fun smartResume(): Long {
        return delegate.useService {
            awaitIResultInterface { callback ->
                it.smartResume(callback)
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
