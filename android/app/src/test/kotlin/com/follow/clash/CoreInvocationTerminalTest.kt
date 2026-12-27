package com.follow.clash

import com.follow.clash.models.SharedState
import com.follow.clash.plugins.CoreInvocation
import com.follow.clash.plugins.PendingCoreInvocations
import com.follow.clash.plugins.coreDeadlineMillis
import com.follow.clash.plugins.forwardCoreInvocation
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class CoreInvocationTerminalTest {
    @Test
    fun deadlineMetadataOnlyReadsTheBoundedPrefix() {
        assertEquals(180_000L, coreDeadlineMillis("""{"data":{"timeout-ms":1}}"""))
        assertEquals(180_000L, coreDeadlineMillis("""{"timeout-ms":999999,"id":"a"}"""))
        assertEquals(15_000L, coreDeadlineMillis("""{"timeout-ms":15000,"id":"a"}"""))
    }

    @Test
    fun droppedReplyExpiresAndLateCallbacksAreIgnored() = runBlocking {
        val pending = PendingCoreInvocations()
        val completions = mutableListOf<String?>()
        val captured = CompletableDeferred<CoreInvocation>()
        withTimeout(5_000) {
            forwardCoreInvocation(
                invoke = { ticket ->
                    captured.complete(ticket)
                    Result.success(Unit)
                },
                complete = completions::add,
                pending = pending,
                timeoutMs = 120,
            )
            val ticket = captured.await()
            assertEquals(0, pending.size())
            ticket("late")
            assertEquals(listOf<String?>(null), completions)
        }
    }

    @Test
    fun detachDuringDispatchAndReattachHaveSeparateTerminals() = runBlocking {
        val pending = PendingCoreInvocations()
        val completions = mutableListOf<String?>()
        val old = CompletableDeferred<CoreInvocation>()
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
            fresh("好")
            pending.failAll()
            assertEquals(listOf(null, "好"), completions)
            assertEquals(0, pending.size())
        }
    }

    @Test
    fun commitSharedStateRejectsStaleSnapshot() {
        val initial = SharedState()
        SessionCommandHandler.sharedState = initial
        val next = initial.copy(currentProfileName = "Profile B")
        val intervening = initial.copy(currentProfileName = "Profile C")
        assertTrue(SessionCommandHandler.commitSharedState(initial, next))
        assertEquals(next, SessionCommandHandler.sharedState)
        assertFalse(SessionCommandHandler.commitSharedState(initial, intervening))
        assertEquals(next, SessionCommandHandler.sharedState)
    }

    @Test
    fun invocationFailureCompletesImmediatelyWithNull() = runBlocking {
        val completions = mutableListOf<String?>()

        forwardCoreInvocation(
            invoke = { Result.failure(IllegalStateException("core unavailable")) },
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
