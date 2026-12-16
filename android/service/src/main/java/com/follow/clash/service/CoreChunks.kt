package com.follow.clash.service

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.withTimeoutOrNull

internal fun (() -> Unit).asAidlAck() = object : IAckInterface.Stub() {
    override fun onAck() = this@asAidlAck()
}

// Bind a separate acknowledgement to each fragment. A late or duplicate
// signal can neither release the next fragment nor resume a coroutine twice.
internal suspend fun sendAcknowledgedChunks(
    chunks: List<ByteArray>,
    ackMs: Long = 5_000L,
    totalMs: Long = 30_000L,
    send: (ByteArray, Boolean, () -> Unit) -> Unit,
): Boolean = withTimeoutOrNull(totalMs) transfer@{
    for ((index, chunk) in chunks.withIndex()) {
        val ack = CompletableDeferred<Unit>()
        if (withTimeoutOrNull(ackMs) {
                send(chunk, index == chunks.lastIndex) { ack.complete(Unit) }
                ack.await()
            } == null) return@transfer false
    }
    chunks.isNotEmpty()
} ?: false
