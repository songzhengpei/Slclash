package com.follow.clash

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Aborted events have no MethodChannel deadline of their own. */
internal class EventChunks(
    private val scope: CoroutineScope,
    private val expiryMs: Long = 35_000L,
) {
    private class Partial {
        val chunks = mutableListOf<ByteArray>()
        lateinit var expiry: Job
    }
    private val pending = mutableMapOf<String, Partial>()

    fun receive(frame: String, data: ByteArray?, last: Boolean, ack: () -> Unit): String? {
        // New senders append a sequence number to the existing event id.
        // An expired stream cannot turn a late tail into a standalone event.
        val id = frame.substringBefore(':')
        val index = if (frame == id) null else frame.substringAfter(':').toIntOrNull() ?: return null
        val payload = synchronized(pending) {
            if (data == null || index != null && index != (pending[id]?.chunks?.size ?: 0)) {
                pending.remove(id)?.expiry?.cancel()
                return null
            }
            if (last) {
                val partial = pending.remove(id)
                partial?.expiry?.cancel()
                (partial?.chunks ?: mutableListOf()).apply { add(data) }
            } else {
                if (id !in pending && pending.size >= 64) return null
                val partial = pending.getOrPut(id) {
                    Partial().apply {
                        expiry = scope.launch {
                            delay(expiryMs)
                            synchronized(pending) { pending.remove(id, this@apply) }
                        }
                    }
                }
                partial.chunks.add(data)
                null
            }
        }
        if (runCatching(ack).isFailure) {
            synchronized(pending) { pending.remove(id)?.expiry?.cancel() }
            return null
        }
        return payload?.let(::completedCorePayload)
    }

    internal fun size(): Int = synchronized(pending) { pending.size }
}
