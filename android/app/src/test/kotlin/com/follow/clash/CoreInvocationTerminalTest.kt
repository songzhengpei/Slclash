package com.follow.clash

import com.follow.clash.plugins.PendingCoreInvocations
import com.follow.clash.plugins.coreDeadlineMillis
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeout
import com.follow.clash.plugins.forwardCoreInvocation
import com.follow.clash.service.models.ServiceOperationResult
import kotlinx.coroutines.runBlocking
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class CoreInvocationTerminalTest {
    @Test
    fun deadlineMetadataOnlyReadsTheBoundedPrefix() {
        assertEquals(180_000L, coreDeadlineMillis("""{"data":{"timeout-ms":1}}"""))
        assertEquals(180_000L, coreDeadlineMillis("""{"timeout-ms":999999,"id":"a"}"""))
        assertEquals(15_000L, coreDeadlineMillis("""{"timeout-ms":15000,"id":"a"}"""))
    }

    @Test
    fun droppedReplyExpiresAndLateChunksAreIgnored() = runBlocking {
        val pending = PendingCoreInvocations()
        val completions = mutableListOf<String?>()
        val captured = CompletableDeferred<com.follow.clash.plugins.CoreInvocation>()
        withTimeout(5_000) {
            forwardCoreInvocation(
                invoke = { ticket ->
                    captured.complete(ticket)
                    ticket.receive(byteArrayOf(1), false) {}
                    Result.success(Unit)
                },
                complete = completions::add,
                pending = pending,
                timeoutMs = 120,
            )
            val ticket = captured.await()
            assertEquals(0, pending.size())
            assertEquals(0, ticket.buffered())
            var acks = 0
            ticket.receive(byteArrayOf(2), true) { acks++ }
            ticket("late")
            assertEquals(0, acks)
            assertEquals(listOf<String?>(null), completions)
        }
    }

    @Test
    fun detachDuringDispatchAndReattachHaveSeparateTerminals() = runBlocking {
        val pending = PendingCoreInvocations()
        val completions = mutableListOf<String?>()
        val old = CompletableDeferred<com.follow.clash.plugins.CoreInvocation>()
        withTimeout(5_000) {
            val stalled = launch(start = CoroutineStart.UNDISPATCHED) {
                forwardCoreInvocation(
                    invoke = { old.complete(it); awaitCancellation() },
                    complete = completions::add,
                    pending = pending,
                )
            }
            assertEquals(1, pending.size())
            old.await()
            pending.failAll()
            stalled.join()
            val fresh = pending.register(completions::add)
            old.await()("late")
            fresh.receive("好".encodeToByteArray().copyOfRange(0, 1), false) {}
            fresh.receive("好".encodeToByteArray().copyOfRange(1, 3), true) {}
            pending.failAll()
            assertEquals(listOf(null, "好"), completions)
            assertEquals(0, pending.size())
        }
    }

    @Test
    fun abortAfterPartialDataNeverReturnsATruncatedReceipt() {
        val pending = PendingCoreInvocations()
        val completions = mutableListOf<String?>()
        val ticket = pending.register(completions::add)
        ticket.receive("{}".encodeToByteArray(), false) {}
        ticket.receive(null, true) {}
        ticket.receive("{}".encodeToByteArray(), true) {}
        val failedAck = pending.register(completions::add)
        failedAck.receive("{}".encodeToByteArray(), true) { error("binder lost") }
        assertEquals(listOf<String?>(null, null), completions)
        assertEquals(0, pending.size())
    }

    @Test
    fun orphanEventExpiresAndAbortDoesNotAffectInterleavedEvents() = runBlocking {
        val events = EventChunks(this, expiryMs = 50)
        events.receive("A", byteArrayOf(1), false) {}
        events.receive("B", "a".encodeToByteArray(), false) {}
        assertNull(events.receive("A", null, true) {})
        assertEquals("ab", events.receive("B", "b".encodeToByteArray(), true) {})
        events.receive("C:0", byteArrayOf(1), false) {}
        assertEquals(1, events.size())
        withTimeout(5_000) { while (events.size() > 0) delay(10) }
        assertNull(events.receive("C:1", "{}".encodeToByteArray(), true) {})
        events.receive("D:0", byteArrayOf(1), false) {}
        assertNull(events.receive("D:2", "{}".encodeToByteArray(), true) {})
        assertEquals(0, events.size())
        events.receive("E:0", "a".encodeToByteArray(), false) {}
        assertEquals("ab", events.receive("E:1", "b".encodeToByteArray(), true) {})
    }

    @Test
    fun onlyConfirmedSettingsSuccessCommitsSharedState() {
        val fence = """{"state":"RUNNING","sessionId":7,"epoch":"e","configRevision":"r"}"""
        val ok = ServiceOperationResult(true, message = """{"fence":$fence,"message":""}""")
        val rejected = ok.copy(message = """{"fence":$fence,"message":"publish failed"}""")
        var commits = 0
        fun commit(): Boolean { commits++; return true }
        assertEquals(rejected, acknowledgeSettingsResult(rejected, ::commit))
        assertEquals(false, acknowledgeSettingsResult(ok.copy(message = "{}"), ::commit).success)
        assertEquals(false, acknowledgeSettingsResult(ok.copy(success = false), ::commit).success)
        assertEquals(0, commits)
        assertEquals(ok, acknowledgeSettingsResult(ok, ::commit))
        assertEquals(1, commits)
        assertEquals(false, acknowledgeSettingsResult(ok) { false }.success)
    }

    @Test
    fun binderFailureCompletesImmediatelyWithNull() = runBlocking {
        val completions = mutableListOf<String?>()

        forwardCoreInvocation(
            invoke = { Result.failure(IllegalStateException("binder disconnected")) },
            complete = completions::add,
        )

        assertEquals(1, completions.size)
        assertNull(completions.single())
    }

    @Test
    fun unexpectedInvocationThrowCompletesImmediatelyWithNull() = runBlocking {
        val completions = mutableListOf<String?>()

        forwardCoreInvocation(
            invoke = { throw IllegalStateException("invoke failed") },
            complete = completions::add,
        )

        assertEquals(listOf<String?>(null), completions)
    }

    @Test
    fun callbackAndFailureStillCompleteExactlyOnce() = runBlocking {
        val completions = mutableListOf<String?>()

        forwardCoreInvocation(
            invoke = { callback ->
                callback("result")
                Result.failure(IllegalStateException("late failure"))
            },
            complete = completions::add,
        )

        assertEquals(listOf<String?>("result"), completions)
    }

    @Test
    fun emptyCorePayloadBecomesTransportNull() {
        assertNull(completedCorePayload(emptyList()))
        assertNull(completedCorePayload(listOf(byteArrayOf())))
        assertEquals("{}", completedCorePayload(listOf("{}".encodeToByteArray())))
    }

    @Test
    fun disconnectCompletesEveryPendingInvocationExactlyOnce() {
        val pending = PendingCoreInvocations()
        val completions = mutableListOf<Pair<String, String?>>()
        val first = pending.register { completions.add("first" to it) }
        pending.register { completions.add("second" to it) }

        assertEquals(2, pending.size())
        pending.failAll()
        first("late result")
        pending.failAll()

        assertEquals(
            setOf("first" to null, "second" to null),
            completions.toSet(),
        )
        assertEquals(2, completions.size)
        assertEquals(0, pending.size())
    }
}
