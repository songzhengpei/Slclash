package com.follow.clash.service

import com.follow.clash.core.Core
import com.follow.clash.common.Phase4Mark
import com.follow.clash.service.models.ServiceErrorCode
import com.follow.clash.service.models.ServiceOperationResult
import com.google.gson.JsonObject
import com.google.gson.JsonParser
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

internal const val CORE_LIFECYCLE_TIMEOUT_MS = 10_000L

// The caller holds the session or physical lifecycle mutex. A cancelled caller
// must not release that mutex while its Go command can still mutate the core.
internal suspend fun setCoreListeners(running: Boolean): Boolean =
    coreLifecycleAction(if (running) "startListener" else "stopListener")

internal suspend fun startCoreListeners(
    start: suspend () -> CoreLifecycleAck = { invokeCoreLifecycleAction("startListener") },
): ServiceOperationResult {
    // The outgoing VPN may still be releasing its ports after Android revokes it.
    var retries = 7
    while (true) {
        val result = start()
        if (result.success) return ServiceOperationResult.success()
        if (!result.portInUse || retries == 0) {
            return ServiceOperationResult.failure(
                ServiceErrorCode.PROXY_LISTENER_START_FAILED,
                result.message ?: "Core listeners did not start",
            )
        }
        retries--
        delay(100L)
    }
}

internal data class CoreLifecycleAck(
    val success: Boolean,
    val message: String? = null,
    val portInUse: Boolean = false,
)

internal suspend fun coreLifecycleAction(
    method: String,
    timeoutMillis: Long = CORE_LIFECYCLE_TIMEOUT_MS,
    invoke: (String, (String?) -> Unit) -> Unit = { data, callback ->
        Core.invokeAction(data, callback)
    },
): Boolean = invokeCoreLifecycleAction(method, timeoutMillis, invoke).success

internal suspend fun invokeCoreLifecycleAction(
    method: String,
    timeoutMillis: Long = CORE_LIFECYCLE_TIMEOUT_MS,
    invoke: (String, (String?) -> Unit) -> Unit = { data, callback ->
        Core.invokeAction(data, callback)
    },
): CoreLifecycleAck = withContext(NonCancellable) {
    val deferred = CompletableDeferred<CoreLifecycleAck>()
    val action = JsonObject().apply {
        addProperty("id", "native-$method")
        addProperty("method", method)
        add("data", com.google.gson.JsonNull.INSTANCE)
    }.toString()
    Phase4Mark.emit(
        "core_listener_action",
        mapOf("method" to method, "phase" to "dispatch"),
    )
    try {
        invoke(action) { result ->
            val ack = runCatching {
                val value = JsonParser.parseString(result).asJsonObject
                CoreLifecycleAck(
                    success = value.get("code").asInt == 0 && value.get("data").asBoolean,
                    message = value.get("message")?.takeUnless { it.isJsonNull }?.asString,
                    portInUse = value.get("portInUse")?.takeUnless { it.isJsonNull }?.asBoolean == true,
                )
            }.getOrDefault(CoreLifecycleAck(false))
            Phase4Mark.emit(
                "core_listener_action",
                mapOf(
                    "method" to method,
                    "phase" to "callback",
                    "result" to ack.success,
                    "port_in_use" to ack.portInUse,
                ),
            )
            deferred.complete(ack)
        }
    } catch (e: Throwable) {
        deferred.complete(CoreLifecycleAck(false, e.message))
    }
    val confirmed = withTimeoutOrNull(timeoutMillis) { deferred.await() }
        ?: CoreLifecycleAck(false, "Core lifecycle action '$method' timed out").also {
            Phase4Mark.emit(
                "core_listener_action",
                mapOf("method" to method, "phase" to "timeout", "result" to false),
            )
        }
    Phase4Mark.emit(
        "core_listener_action",
        mapOf("method" to method, "phase" to "complete", "result" to confirmed.success),
    )
    confirmed
}
