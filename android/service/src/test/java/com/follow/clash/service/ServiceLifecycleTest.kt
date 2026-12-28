package com.follow.clash.service

import com.follow.clash.service.models.ServiceOperationResult
import com.follow.clash.service.models.SessionTransitions
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class ServiceLifecycleTest {
    private val access = LifecycleAccess()
    private val lifecycle = ServiceLifecycle(access)

    private fun stop() = synchronized(lifecycle) {
        lifecycle.stopping().also { access.invalidate() }
    }

    @Test
    fun smartRequestsCannotSupersedePhysicalStopOrAnExplicitRestart() {
        val staleStart = lifecycle.start()
        val done = stop()
        val stopVersion = lifecycle.version
        assertNull(lifecycle.smartRequest())
        assertEquals(stopVersion, lifecycle.version)
        val restart = lifecycle.start()
        assertNull(lifecycle.smartRequest())
        assertFalse(lifecycle.accept(restart))
        done.complete(Unit)
        assertFalse(lifecycle.accept(staleStart))
        assertTrue(lifecycle.accept(restart))
        assertFalse(access.current.blocked)
        assertTrue(lifecycle.allows(access.current))
    }

    @Test
    fun restartWaitsForPhysicalCleanupAndASecondStopWins() = runBlocking {
        val events = mutableListOf<String>()
        val first = stop()
        val start = lifecycle.start()
        val restart = launch(start = CoroutineStart.UNDISPATCHED) {
            start.previousStop?.await()
            if (lifecycle.accept(start)) events += "start"
        }
        val second = stop()
        events += "physical stop"
        first.complete(Unit)
        restart.join()
        assertEquals(listOf("physical stop"), events)
        second.complete(Unit)
        assertTrue(access.current.blocked)
        assertTrue(lifecycle.accept(lifecycle.start()))
    }

    @Test
    fun stalePhysicalServiceCannotRevokeTheReplacementEvenWithTheSameSessionId() {
        class Physical : IBaseService {
            override suspend fun start() = ServiceOperationResult.success()
            override suspend fun stop() = ServiceOperationResult.success()
            override fun isOperational() = true
        }
        val old = Physical()
        val next = Physical()
        val running = SessionTransitions.running(SessionTransitions.starting(8L, 20L))
        assertTrue(ownsRevokedSession(old, old, 8L, running))
        assertFalse(ownsRevokedSession(old, null, 8L, running))
        assertFalse(ownsRevokedSession(old, next, 8L, running))
        assertFalse(ownsRevokedSession(next, next, 7L, running))
    }

    @Test
    fun queuedSmartCommandOrStartCannotAbandonAnInFlightSettingsReplacement() {
        val owner = access.current
        val version = lifecycle.version
        assertTrue(lifecycle.ownsSettings(version, owner, touched = false))
        lifecycle.smartRequest()
        assertFalse(lifecycle.ownsSettings(version, owner, touched = false))
        assertTrue(lifecycle.ownsSettings(version, owner, touched = true))
        lifecycle.start()
        assertTrue(lifecycle.ownsSettings(version, owner, touched = true))
        assertTrue(lifecycle.detach(owner) {})
    }

    @Test
    fun revokeDuringOldServiceShutdownRetainsDelegateUntilRevocationFinishes() {
        val owner = access.current
        val version = lifecycle.version
        val physical = Any()
        var delegate: Any? = physical
        val done = stop()
        assertFalse(lifecycle.ownsSettings(version, owner, touched = true))
        assertFalse(lifecycle.detach(owner) { delegate = null })
        assertTrue(delegate === physical)
        assertTrue(lifecycle.detach(null) { delegate = null })
        assertNull(delegate)
        done.complete(Unit)
    }

    @Test
    fun supersededPauseAndSettingsMustNotRecreateTun() {
        val owner = access.current
        val settings = lifecycle.version
        assertTrue(lifecycle.allows(owner))
        val done = stop()
        assertFalse(lifecycle.allows(owner))
        assertFalse(settings == lifecycle.version)
        done.complete(Unit)
        assertTrue(lifecycle.accept(lifecycle.start()))
        assertFalse(lifecycle.allows(owner))
        assertTrue(lifecycle.allows(access.current))
    }
}
