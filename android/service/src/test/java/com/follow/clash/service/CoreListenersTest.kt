package com.follow.clash.service

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class CoreListenersTest {
    @Test
    fun cancellationCannotReleaseLifecycleMutexBeforeGoAcknowledges() = runBlocking {
        val gate = Mutex()
        val callback = CompletableDeferred<(String?) -> Unit>()
        val first = launch(start = CoroutineStart.UNDISPATCHED) {
            gate.withLock {
                coreLifecycleAction("stopListener") { _, complete -> callback.complete(complete) }
            }
        }
        val complete = callback.await()
        first.cancel()
        var nextStarted = false
        val next = launch(start = CoroutineStart.UNDISPATCHED) {
            gate.withLock { nextStarted = true }
        }
        assertFalse(nextStarted)
        complete("""{"code":0,"data":true}""")
        first.join()
        next.join()
        assertTrue(nextStarted)
    }

    @Test
    fun onlyConfirmedBooleanSuccessAcknowledgesMutation() = runBlocking {
        suspend fun result(raw: String?) = coreLifecycleAction("startListener") { action, complete ->
            assertTrue(action.contains("startListener"))
            complete(raw)
        }
        assertTrue(result("""{"code":0,"data":true}"""))
        assertFalse(result("""{"code":0,"data":false}"""))
        assertFalse(result("""{"code":-1,"data":true}"""))
        assertFalse(result(null))
        assertFalse(result("invalid"))
    }

    @Test
    fun bindFailureCarriesPortAndDoesNotAcknowledgeStartup() = runBlocking {
        val failure = invokeCoreLifecycleAction("startListener") { _, complete ->
            complete("""{"code":-1,"data":false,"message":"Mixed proxy port 7890: address already in use","portInUse":true}""")
        }
        assertFalse(failure.success)
        assertTrue(failure.portInUse)
        val result = startCoreListeners { failure }
        assertFalse(result.success)
        assertEquals("PROXY_LISTENER_START_FAILED", result.errorCode)
        assertEquals("Mixed proxy port 7890: address already in use", result.message)
    }

    @Test
    fun startupRetriesWhenRevokedVpnReleasesPort() = runBlocking {
        var attempts = 0
        val result = startCoreListeners {
            attempts++
            if (attempts == 1) CoreLifecycleAck(false, portInUse = true) else CoreLifecycleAck(true)
        }
        assertTrue(result.success)
        assertEquals(2, attempts)
    }

    @Test
    fun stalledCoreCallbackTimesOutInsteadOfDeadlocking() = runBlocking {
        val gate = Mutex()
        var nextAcquired = false
        gate.withLock {
            val ack = invokeCoreLifecycleAction("stopListener", timeoutMillis = 50L) { _, _ ->
                // Simulate stalled Go callback
            }
            assertFalse(ack.success)
            assertTrue(ack.message?.contains("timed out") == true)
        }
        gate.withLock { nextAcquired = true }
        assertTrue(nextAcquired)
    }
}
