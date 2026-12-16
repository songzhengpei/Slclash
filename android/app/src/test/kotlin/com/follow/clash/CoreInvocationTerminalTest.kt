package com.follow.clash

import com.follow.clash.plugins.PendingCoreInvocations
import com.follow.clash.plugins.forwardCoreInvocation
import com.follow.clash.service.models.ServiceOperationResult
import kotlinx.coroutines.runBlocking
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class CoreInvocationTerminalTest {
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
