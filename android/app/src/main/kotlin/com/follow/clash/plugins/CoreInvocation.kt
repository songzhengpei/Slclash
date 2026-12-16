package com.follow.clash.plugins

import com.follow.clash.completedCorePayload
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import java.util.concurrent.atomic.AtomicReference

private const val MAX_TIMEOUT_MS = 180_000L

// Dart puts this optional metadata first. Do not decode the payload on main.
// Legacy actions use the previous three-minute default.
private val deadlinePrefix = Regex("""^\{"timeout-ms":(\d{1,9}),""")
internal fun coreDeadlineMillis(data: String): Long =
    deadlinePrefix.find(data)?.groupValues?.get(1)?.toLong()?.coerceIn(1L, MAX_TIMEOUT_MS)
        ?: MAX_TIMEOUT_MS

internal class CoreInvocation(complete: (String?) -> Unit) : (String?) -> Unit {
    private val finish = AtomicReference<((String?) -> Unit)?>(complete)
    private val chunks = mutableListOf<ByteArray>()
    val done = CompletableDeferred<Unit>()

    override fun invoke(value: String?) {
        val callback = finish.getAndSet(null) ?: return
        synchronized(chunks) { chunks.clear() }
        done.complete(Unit)
        callback(value)
    }

    fun receive(data: ByteArray?, last: Boolean, ack: () -> Unit) {
        if (data == null) return invoke(null)
        val payload = synchronized(chunks) {
            if (finish.get() == null) return
            chunks.add(data)
            if (last) chunks.toList() else null
        }
        if (runCatching(ack).isFailure) return invoke(null)
        if (payload != null) invoke(completedCorePayload(payload))
    }

    internal fun buffered(): Int = synchronized(chunks) { chunks.size }
}

internal class PendingCoreInvocations {
    private val pending = mutableSetOf<CoreInvocation>()

    fun register(complete: (String?) -> Unit): CoreInvocation {
        lateinit var ticket: CoreInvocation
        ticket = CoreInvocation { value ->
            synchronized(pending) { pending.remove(ticket) }
            complete(value)
        }
        synchronized(pending) { pending.add(ticket) }
        return ticket
    }

    fun failAll() {
        val snapshot = synchronized(pending) { pending.toList().also { pending.clear() } }
        snapshot.forEach { runCatching { it(null) } }
    }

    internal fun size(): Int = synchronized(pending) { pending.size }
}

internal suspend fun forwardCoreInvocation(
    invoke: suspend (CoreInvocation) -> Result<Unit>,
    complete: (String?) -> Unit,
    pending: PendingCoreInvocations = PendingCoreInvocations(),
    timeoutMs: Long = MAX_TIMEOUT_MS,
) = coroutineScope {
    val ticket = pending.register(complete)
    // Synchronous Binder delivery may take longer than the caller's budget.
    // The independent waiter still detaches the Flutter result and byte buffers.
    val dispatch = launch(Dispatchers.IO) {
        if (ticket.done.isCompleted) return@launch
        runCatching { invoke(ticket) }.fold(
            onSuccess = { it.onFailure { ticket(null) } },
            onFailure = { ticket(null) },
        )
    }
    try {
        withTimeoutOrNull(timeoutMs) { ticket.done.await() }
    } finally {
        dispatch.cancel()
        ticket(null)
    }
    Unit
}
