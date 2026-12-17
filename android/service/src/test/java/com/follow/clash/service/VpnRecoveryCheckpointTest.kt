package com.follow.clash.service

import com.follow.clash.common.AccessControlMode
import com.follow.clash.service.models.AccessControlProps
import com.follow.clash.service.models.ServiceErrorCode
import com.follow.clash.service.models.ServiceOperationResult
import com.follow.clash.service.models.SessionSnapshot
import com.follow.clash.service.models.SessionState
import com.follow.clash.service.models.VpnOptions
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeout
import java.io.File
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class VpnRecoveryCheckpointTest {
    // Model SharedPreferences' separate process cache and last successful write.
    private class Disk : RecoveryStorage {
        override var installEpoch = 123L
        override var checkpoint: String? = null
        override var grantId: String? = null
        var grant: String? = null
        var failClears = 0
        var rejectDelete = false
        var beforeSave: () -> Unit = {}
        var beforeDelete: () -> Unit = {}
        var grantFile: File? = null
        var failSync = false
        var failNextSave = false
        val clears = mutableListOf<String>()
        private var persisted: String? = null
        private var persistedId: String? = null

        override fun commit(raw: String?, grantId: String): Boolean {
            if (raw != null) beforeSave()
            if (checkpoint == raw && this.grantId == grantId) return true
            checkpoint = raw
            this.grantId = grantId
            if (raw != null && failNextSave) {
                failNextSave = false
                return false
            }
            if (raw == null) {
                clears.add(grantId)
                if (clears.size <= failClears) return false
            }
            persisted = raw
            persistedId = grantId
            return true
        }

        override fun readGrant() = grantFile?.takeIf { it.exists() }?.readText() ?: grant
        override fun writeGrant(value: String, current: () -> Boolean) {
            val file = grantFile
            if (file == null) {
                check(current())
                grant = value
            } else {
                // Windows File.renameTo refuses to replace existing files.
                // Require the same atomic replacement as Android's rename.
                publishRecoveryGrant(file, value, current, replace = { from, to ->
                    Files.move(
                        from.toPath(), to.toPath(),
                        StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING,
                    )
                }) {
                    check(it.channel.size() == value.toByteArray().size.toLong())
                    if (failSync) error("sync after full write")
                    it.fd.sync()
                }
            }
        }
        override fun revokeGrant() {
            beforeDelete()
            if (rejectDelete) error("unwritable")
            grantFile?.delete()
            grant = null
        }

        fun restart(): VpnRecoveryStore {
            checkpoint = persisted
            grantId = persistedId
            return VpnRecoveryStore(this, RecoveryAccess())
        }
    }

    private inner class Fixture(val scope: CoroutineScope) {
        val disk = Disk()
        val gate = RecoveryAccess()
        val store = VpnRecoveryStore(disk, gate)
        val lifecycle = Mutex()
        val delays = mutableListOf<Long>()
        val done = CompletableDeferred<Unit>()
        var confirmed = false
        var pendingSignals = 0

        init {
            check(store.save(checkpoint(), authorize = true))
        }

        fun stop(
            timeout: Long = 2_000L,
            owner: RecoveryAccess.Generation = gate.invalidate(),
            beforeRetry: suspend () -> Unit = {},
        ) = RecoveryRevocation(
            access = gate,
            owner = owner,
            clear = store::clear,
            report = { number, ok -> if (number == 5 && !ok) done.complete(Unit) },
            scope = scope,
            lifecycle = lifecycle,
            confirmationTimeoutMillis = timeout,
            wait = { delays.add(it); beforeRetry() },
            onPending = { pendingSignals++ },
        )

        suspend fun finish(stop: RecoveryRevocation) =
            lifecycle.withLock { stop.finishLocked { confirmed = true; done.complete(Unit) } }

        var snapshot = SessionSnapshot.stopped()
        var revocations = 0

        val service = ServiceLifecycle(gate)
        val queued = QueuedRecovery()
        var forceNonSticky = false

        fun dispatch(ownsService: Boolean = true): CompletableDeferred<ServiceOperationResult> {
            val reply = CompletableDeferred<ServiceOperationResult>()
            dispatchDormantStop(
                service, scope, lifecycle, store,
                ownsService = { ownsService },
                snapshot = { snapshot },
                publish = { snapshot = it },
                cancelRecovery = { forceNonSticky = true; queued.clear() },
                begin = { owner ->
                    revocations++
                    stop(owner = owner)
                },
                reply = { reply.complete(it) },
            )
            return reply
        }

        suspend fun stopDormant() = dispatch().await()
    }

    @Test
    fun binderAdmissionFencesRecoveryEvenWhenItsWorkerLosesTheMutexRace() = runBlocking {
        val f = Fixture(this)
        val prior = f.gate.current
        val claim = RecoveryClaim(requireNotNull(f.store.readValid()))
        f.queued.schedule(claim)
        val result = f.dispatch()
        // No yield since Binder dispatch. Take runLock before the stop worker.
        f.lifecycle.withLock {
            assertFalse(result.isCompleted)
            assertEquals(0, f.revocations)
            assertTrue(f.forceNonSticky)
            assertFalse(f.service.allows(prior))
            assertNull(f.store.readValid())
            assertNull(f.store.peekValid())
            assertEquals(WatchdogAction.CANCEL, f.store.watchdogAction())
            assertEquals(SessionState.STOPPED, f.queued.expose(f.snapshot).state)
            assertTrue(f.disk.clears.isEmpty())
        }
        val next = f.service.start()
        assertFalse(f.service.accept(next))
        assertTrue(result.await().success)
        assertEquals(0, f.pendingSignals)
        assertNull(f.disk.restart().readValid())
        assertTrue(f.service.accept(next))
        assertTrue(f.store.save(checkpoint().copy(sessionId = 99L), authorize = true))
        assertEquals(99L, f.store.readValid()?.sessionId)
    }

    @Test
    fun staleBinderCannotReserveAndEmptyStopDoesNotInvalidateAQueuedStart() = runBlocking {
        val f = Fixture(this)
        val prior = f.gate.current
        assertFalse(f.dispatch(ownsService = false).await().success)
        assertTrue(prior === f.gate.current)
        assertFalse(f.forceNonSticky)
        assertTrue(f.store.clear())
        val result = f.dispatch()
        val start = f.service.start()
        assertFalse(f.service.accept(start))
        assertTrue(result.await().success)
        assertTrue(f.service.accept(start))
        assertEquals(0, f.revocations)
    }

    @Test
    fun explicitStopBeforeRecoveryQueuedBlocksEveryLateRecoverySource() = runBlocking {
        val f = Fixture(this)
        assertEquals(SessionState.STOPPED, QueuedRecovery().expose(f.snapshot).state)
        assertEquals(checkpoint(), f.store.peekValid())
        val result = f.stopDormant()
        assertTrue(result.success)
        assertNull(result.errorCode)
        assertEquals(1, f.revocations)
        assertNull(f.store.peekValid())
        assertNull(f.store.readValid())
        assertEquals(WatchdogAction.CANCEL, f.store.watchdogAction())
        assertNull(f.disk.restart().readValid())
        val service = ServiceLifecycle(f.gate)
        assertTrue(service.accept(service.start()))
        assertTrue(f.store.save(checkpoint().copy(sessionId = 999L), authorize = true))
        assertEquals(999L, f.store.readValid()?.sessionId)
    }

    @Test
    fun emptyStoreLeavesLocalPreparationAloneAndZeroIdNeverStopsReplacement() = runBlocking {
        val f = Fixture(this)
        assertTrue(f.store.clear())
        val writes = f.disk.clears.size
        assertTrue(f.stopDormant().success)
        assertEquals(0, f.revocations)
        assertFalse(f.gate.current.blocked)
        assertEquals(writes, f.disk.clears.size)
        assertTrue(f.store.save(checkpoint(), authorize = true))
        for (state in listOf(SessionState.STARTING, SessionState.RUNNING, SessionState.PAUSED)) {
            val active = SessionSnapshot(sessionId = 8L, state = state)
            f.snapshot = active
            assertFalse(f.stopDormant().success)
            assertTrue(f.snapshot === active)
        }
        assertEquals(0, f.revocations)
        assertEquals(checkpoint(), f.store.readValid())
    }

    @Test
    fun dormantRemovalFailureIsQueryableUntilExplicitRetryConfirmsIt() = runBlocking {
        val f = Fixture(this)
        f.disk.failClears = Int.MAX_VALUE
        f.disk.rejectDelete = true
        val result = f.stopDormant()
        withTimeout(2_000L) { f.done.await() }
        assertTrue(result.success)
        assertEquals(ServiceErrorCode.RECOVERY_REVOCATION_PENDING, result.errorCode)
        assertEquals(1, f.pendingSignals)
        assertEquals(SessionState.STOPPED, f.snapshot.state)
        assertEquals(result.errorCode, f.snapshot.lastErrorCode)
        assertNull(f.store.readValid())
        f.disk.failClears = 0
        f.disk.rejectDelete = false
        val retry = f.stopDormant()
        assertTrue(retry.success)
        assertNull(retry.errorCode)
        assertNull(f.snapshot.lastErrorCode)
        assertNull(f.disk.restart().readValid())
    }

    @Test
    fun fullGrantWriteFollowedBySyncFailureCannotAuthorizeFailedStartAfterRestart() {
        val directory = Files.createTempDirectory("recovery-test").toFile()
        val file = File(directory, "grant")
        try {
            val disk = Disk().apply { grantFile = file }
            val store = VpnRecoveryStore(disk, RecoveryAccess())
            assertTrue(store.save(checkpoint(), authorize = true))
            val previous = file.readText()
            disk.failSync = true
            assertFalse(store.save(checkpoint().copy(updatedAt = 14L), authorize = true))
            assertEquals(previous, file.readText())
            assertNull(disk.restart().readValid())
            assertFalse(File(directory, "grant.pending").exists())
            disk.failSync = false
            assertTrue(store.save(checkpoint(), authorize = true))
            assertEquals(checkpoint(), disk.restart().readValid())
        } finally {
            file.delete()
            directory.delete()
        }
    }

    @Test
    fun permanentFailureOfBothMediaBlocksThisProcessButCannotChangeDurableHistory() = runBlocking {
        val f = Fixture(this)
        f.disk.failClears = Int.MAX_VALUE
        f.disk.rejectDelete = true
        assertFalse(f.finish(f.stop()))
        f.done.await()
        assertFalse(f.confirmed)
        assertNull(f.store.readValid())
        assertEquals(5, f.disk.clears.distinct().size)
        // Neither medium was writable. A new process cannot tell that a
        // stop occurred, so the original checkpoint is still recoverable.
        assertEquals(checkpoint(), f.disk.restart().readValid())
        assertNull(f.store.peekValid())
    }

    @Test
    fun busyMetadataSaveDefersHeartbeatWithoutAuthorizingRecoveryOrCancellingAlarm() = runBlocking {
        val f = Fixture(this)
        val entered = CompletableDeferred<Unit>()
        val release = CountDownLatch(1)
        f.disk.beforeSave = {
            entered.complete(Unit)
            check(release.await(5, TimeUnit.SECONDS))
        }
        val saving = async(Dispatchers.IO) {
            f.store.save(checkpoint().copy(updatedAt = 99L))
        }
        try {
            withTimeout(2_000L) { entered.await() }
            assertEquals(WatchdogAction.RETRY, f.store.watchdogAction())
            assertNull(f.store.readValid())
        } finally {
            release.countDown()
        }
        assertTrue(saving.await())
        assertEquals(WatchdogAction.ARM, f.store.watchdogAction())
        f.gate.invalidate()
        assertEquals(WatchdogAction.CANCEL, f.store.watchdogAction())
    }

    @Test
    fun stalledEraseReleasesLifecycleAndConfirmsOnlyWhenDiskCompletes() = runBlocking {
        val f = Fixture(this)
        val entered = CompletableDeferred<Unit>()
        val release = CountDownLatch(1)
        f.disk.beforeDelete = {
            check(!f.lifecycle.isLocked || !entered.isCompleted)
            entered.complete(Unit)
            check(release.await(5, TimeUnit.SECONDS))
        }
        val stop = f.stop(timeout = 30L)
        try {
            withTimeout(2_000L) {
                entered.await()
                assertFalse(f.finish(stop))
                f.lifecycle.withLock {
                    assertFalse(f.confirmed)
                    assertNull(f.store.readValid())
                    assertNull(f.store.peekValid())
                }
            }
        } finally {
            release.countDown()
        }
        withTimeout(2_000L) { f.done.await() }
        assertTrue(f.confirmed)
        assertEquals(2, f.disk.clears.size)
        assertNull(f.disk.restart().readValid())
    }

    @Test
    fun stalledEraseCannotClearOrConfirmAfterNewAuthorizedStart() = runBlocking {
        val f = Fixture(this)
        val entered = CompletableDeferred<Unit>()
        val release = CountDownLatch(1)
        f.disk.beforeDelete = {
            entered.complete(Unit)
            check(release.await(5, TimeUnit.SECONDS))
        }
        val stop = f.stop(timeout = 30L)
        val next = checkpoint().copy(updatedAt = 99L)
        try {
            withTimeout(2_000L) {
                entered.await()
                assertFalse(f.finish(stop))
                f.lifecycle.withLock {
                    assertTrue(f.gate.acceptStart(f.gate.current))
                    assertFalse(stop.isCurrent)
                    assertNull(f.store.readValid())
                    assertFalse(f.store.save(next, authorize = true))
                }
            }
        } finally {
            release.countDown()
        }
        assertTrue(f.store.save(next, authorize = true))
        checkNotNull(coroutineContext[kotlinx.coroutines.Job]).children.toList().forEach { it.join() }
        assertFalse(f.confirmed)
        assertEquals(1, f.disk.clears.size)
        assertEquals(next, f.disk.restart().readValid())
    }

    @Test
    fun secondEraseForcesADiskWriteEvenWhenFailedFirstEraseChangedMemory() = runBlocking {
        val f = Fixture(this)
        f.disk.failClears = 1
        f.disk.rejectDelete = true
        assertTrue(f.finish(f.stop()))
        assertEquals(2, f.disk.clears.distinct().size)
        assertTrue(f.delays.isEmpty())
        assertNull(f.disk.restart().readValid())
    }

    @Test
    fun stoppedAndRevokedReportUnconfirmedDeletionUntilBoundedRetrySucceeds() = runBlocking {
        val f = Fixture(this)
        f.disk.failClears = 2
        val confirmed = f.finish(f.stop())
        assertFalse(confirmed)
        val reply = ServiceOperationResult.success().withRevocation(confirmed)
        assertTrue(reply.success)
        assertEquals(ServiceErrorCode.RECOVERY_REVOCATION_PENDING, reply.errorCode)
        val failed = ServiceOperationResult.failure(ServiceErrorCode.SERVICE_DISCONNECTED)
        assertEquals(failed, failed.withRevocation(confirmed))
        val stopped = SessionSnapshot.stopped().withRevocation(confirmed)
        assertEquals(SessionState.STOPPED, stopped.state)
        assertEquals(reply.errorCode, stopped.lastErrorCode)
        val revoked = SessionSnapshot.stopped(ServiceErrorCode.VPN_REVOKED, "revoked")
            .withRevocation(confirmed)
        assertEquals(ServiceErrorCode.VPN_REVOKED, revoked.lastErrorCode)
        assertTrue(revoked.lastErrorMessage!!.contains("unconfirmed"))
        f.done.await()
        assertTrue(f.confirmed)
        assertEquals(listOf(250L), f.delays)
        assertNull(f.disk.restart().readValid())
    }

    @Test
    fun survivingRecordCannotRecoverWithoutIndependentAuthorizationAfterProcessDeath() = runBlocking {
        val f = Fixture(this)
        f.disk.failClears = Int.MAX_VALUE
        assertFalse(f.finish(f.stop()))
        f.done.await()
        assertEquals(5, f.disk.clears.distinct().size)
        assertEquals(3, f.delays.size)
        assertFalse(f.confirmed)
        val restarted = f.disk.restart()
        assertTrue(f.disk.checkpoint != null)
        assertNull(restarted.peekValid())
        assertNull(restarted.readValid())
        assertFalse(restarted.save(checkpoint()))
    }

    @Test
    fun staleRetryCannotEraseAnExplicitRestartEvenWithReusedSessionId() = runBlocking {
        val f = Fixture(this)
        val oldGrant = f.disk.grant
        val resume = CompletableDeferred<Unit>()
        f.disk.failClears = 2
        val revocation = f.stop { resume.await() }
        assertFalse(f.finish(revocation))
        val next = checkpoint().copy(updatedAt = 99L)
        f.lifecycle.withLock {
            assertTrue(f.gate.acceptStart(f.gate.current))
            assertNull(f.store.readValid())
            assertFalse(f.store.save(next))
            assertTrue(f.store.save(next, authorize = true))
        }
        resume.complete(Unit)
        kotlinx.coroutines.yield()
        assertFalse(revocation.isCurrent)
        assertEquals(2, f.disk.clears.size)
        assertEquals(next, f.disk.restart().readValid())
        f.disk.grant = oldGrant
        assertNull(f.store.readValid())
    }

    @Test
    fun inFlightSaveCannotPublishAfterStopAndOlderStartCannotReopenGate() = runBlocking {
        val f = Fixture(this)
        val saving = CompletableDeferred<Unit>()
        val release = CountDownLatch(1)
        val beforeStop = f.gate.current
        f.disk.beforeSave = {
            saving.complete(Unit)
            check(release.await(5, TimeUnit.SECONDS))
        }
        val saved = async(Dispatchers.IO) { f.store.save(checkpoint().copy(updatedAt = 98L)) }
        saving.await()
        val stop = f.stop()
        assertTrue(f.gate.current.blocked)
        release.countDown()
        assertFalse(saved.await())
        assertFalse(f.gate.acceptStart(beforeStop))
        assertFalse(f.store.save(checkpoint(), authorize = true))
        assertTrue(f.finish(stop))
        assertNull(f.disk.restart().readValid())
    }

    @Test
    fun unknownInstallOrMissingMismatchedGrantCannotAuthorizeRecovery() = runBlocking {
        val f = Fixture(this)
        assertEquals(checkpoint(), f.disk.restart().peekValid())
        f.disk.installEpoch = 0L
        assertNull(f.store.readValid())
        f.disk.installEpoch = 124L
        assertNull(f.store.peekValid())
        f.disk.installEpoch = 123L
        f.disk.checkpoint = VpnRecoveryCheckpointCodec.encode(checkpoint().copy(sessionId = 8L))
        assertNull(f.store.peekValid())
        f.disk.checkpoint = VpnRecoveryCheckpointCodec.encode(checkpoint())
        f.disk.grantId = null
        assertNull(f.store.readValid())
    }

    @Test
    fun applicationSessionBoundarySurvivesRecoveryAndDefaultsForLegacyRecords() {
        val source = checkpoint().copy(applicationRetentionStartedAt = 12L)
        assertEquals(source, VpnRecoveryCheckpointCodec.decode(VpnRecoveryCheckpointCodec.encode(source)))
        assertEquals(12L, source.withState(SessionState.PAUSED, 100).applicationRetentionStartedAt)
        assertEquals(12L, source.withFailureCount(1, 101).applicationRetentionStartedAt)
        val legacy = com.google.gson.JsonParser.parseString(VpnRecoveryCheckpointCodec.encode(source)).asJsonObject
        legacy.remove("applicationRetentionStartedAt")
        assertEquals(0L, VpnRecoveryCheckpointCodec.decode(legacy.toString())!!.applicationRetentionStartedAt)
    }
    @Test
    fun applicationPauseReasonIsCompatibleWithOldNetworkOnlyCheckpoint() {
        val source = checkpoint(state = SessionState.PAUSED).copy(applicationPauseActive = true)
        assertEquals(source, VpnRecoveryCheckpointCodec.decode(VpnRecoveryCheckpointCodec.encode(source)))
        val legacy = com.google.gson.JsonParser.parseString(VpnRecoveryCheckpointCodec.encode(source)).asJsonObject
        legacy.remove("applicationPauseActive")
        assertFalse(VpnRecoveryCheckpointCodec.decode(legacy.toString())!!.applicationPauseActive)
        assertFalse(checkpoint(state = SessionState.PAUSED).applicationPauseActive)
        assertFalse(source.withState(SessionState.RUNNING, 100).applicationPauseActive)
    }
    private val options = VpnOptions(
        enable = true,
        port = 7890,
        ipv6 = true,
        dnsHijacking = true,
        accessControlProps = AccessControlProps(
            enable = true,
            mode = AccessControlMode.REJECT_SELECTED,
            acceptList = listOf("com.example.accept"),
            rejectList = listOf("com.example.reject"),
        ),
        allowBypass = false,
        systemProxy = false,
        bypassDomain = listOf("example.com"),
        stack = "mixed",
        routeAddress = listOf("0.0.0.0/0", "::/0"),
    )

    private fun checkpoint(
        state: String = SessionState.RUNNING,
        failures: Int = 0,
        installEpoch: Long = 123L,
    ) = VpnRecoveryCheckpoint(
        installEpoch = installEpoch,
        sessionId = 7L,
        startedAt = 11L,
        state = state,
        setup = QuickSetupPayload("{\"home-dir\":\"/data\"}", "{\"test-url\":\"https://example.com\"}"),
        options = options,
        recoveryFailures = failures,
        updatedAt = 13L,
    )

    @Test
    fun observerReattachRequiresTheSameActiveSessionAndKeepsOnlyItsOwnPauseEvidence() {
        val stamp = ManualResumeStamp("scope", "wifi", null)
        val saved = checkpoint().copy(
            manualResume = stamp, applicationPauseActive = true, applicationRetentionStartedAt = 12L,
        )
        val active = SessionSnapshot(saved.sessionId, saved.state, saved.startedAt)
        val running = requireNotNull(saved.forObserverReattach(active))
        assertEquals(stamp, running.manualResume)
        assertFalse(running.applicationPauseActive)
        val paused = saved.copy(state = SessionState.PAUSED)
        val locked = requireNotNull(paused.forObserverReattach(active.copy(state = SessionState.PAUSED)))
        assertTrue(locked.applicationPauseActive)
        assertEquals(12L, locked.applicationRetentionStartedAt)
        assertNull(locked.manualResume)
        assertNull(paused.forObserverReattach(active))
        assertNull(saved.forObserverReattach(active.copy(sessionId = active.sessionId + 1)))
        assertNull(saved.forObserverReattach(active.copy(startedAt = active.startedAt + 1)))
        for (state in listOf(SessionState.STOPPED, SessionState.STARTING, SessionState.STOPPING)) {
            assertNull(saved.copy(state = state).forObserverReattach(active.copy(state = state)))
        }
    }

    @Test
    fun failedManualResumeDoesNotAuthorizeTheMutatedPreferenceCache() {
        val disk = Disk()
        val store = disk.restart()
        val paused = checkpoint(SessionState.PAUSED)
        assertTrue(store.save(paused, authorize = true))
        val running = checkpoint().copy(manualResume = ManualResumeStamp("a".repeat(64), "b".repeat(64), null))
        for (authorize in listOf(false, true)) {
            disk.failNextSave = true
            assertFalse(store.save(running, authorize))
            assertEquals(paused, store.readValid())
            assertEquals(paused, disk.restart().readValid())
        }
    }

    @Test
    fun checkpointRoundTripsAllExplicitVpnFields() {
        val source = checkpoint(state = SessionState.PAUSED)

        val decoded = VpnRecoveryCheckpointCodec.decode(
            VpnRecoveryCheckpointCodec.encode(source),
        )

        assertEquals(source, decoded)
    }

    @Test
    fun corruptedOrUnsupportedCheckpointFailsClosed() {
        assertNull(VpnRecoveryCheckpointCodec.decode("not-json"))
        val unsupported = VpnRecoveryCheckpointCodec.encode(
            checkpoint().copy(schemaVersion = VPN_RECOVERY_SCHEMA_VERSION + 1),
        )
        assertNull(VpnRecoveryCheckpointCodec.decode(unsupported))
        assertNull(
            VpnRecoveryCheckpointCodec.decode(
                VpnRecoveryCheckpointCodec.encode(
                    checkpoint().copy(options = options.copy(enable = false)),
                )
            )
        )
    }

    @Test
    fun installChangeAndExhaustedFailuresInvalidateRecovery() {
        assertTrue(isCheckpointCompatible(checkpoint(), installEpoch = 123L))
        assertFalse(isCheckpointCompatible(checkpoint(), installEpoch = 124L))
        assertFalse(
            isCheckpointCompatible(
                checkpoint(failures = VPN_RECOVERY_MAX_FAILURES),
                installEpoch = 123L,
            )
        )
    }

    @Test
    fun explicitStopAlwaysOverridesStickyCheckpoint() {
        assertTrue(shouldKeepVpnServiceSticky(forceNonSticky = false, checkpointValid = true))
        assertFalse(shouldKeepVpnServiceSticky(forceNonSticky = true, checkpointValid = true))
        assertFalse(shouldKeepVpnServiceSticky(forceNonSticky = false, checkpointValid = false))
    }

    @Test
    fun systemOrVpnAnchorRequestSchedulesOnlyOneRecoveryActor() {
        assertTrue(
            shouldStartStickyRecovery(
                recoveryRequested = true,
                checkpointValid = true,
                recoveryAlreadyActive = false,
            )
        )
        assertFalse(
            shouldStartStickyRecovery(
                recoveryRequested = false,
                checkpointValid = true,
                recoveryAlreadyActive = false,
            )
        )
        assertFalse(
            shouldStartStickyRecovery(
                recoveryRequested = true,
                checkpointValid = false,
                recoveryAlreadyActive = false,
            )
        )
        assertFalse(
            shouldStartStickyRecovery(
                recoveryRequested = true,
                checkpointValid = true,
                recoveryAlreadyActive = true,
            )
        )
    }

    @Test
    fun persistedSharedStateSuppliesSetupWhenCoreWasAlreadyInitialized() {
        val payload = quickSetupPayloadFromSharedState(
            rawSharedState = """{"setupParams":{"selected-map":{"GLOBAL":"Proxy"},"test-url":"https://example.com"},"vpnOptions":{}}""",
            homeDir = "/data/user/0/app/files",
            sdkInt = 37,
        )

        assertEquals(
            "{\"home-dir\":\"/data/user/0/app/files\",\"version\":37}",
            payload?.initParamsJson,
        )
        assertEquals(
            "{\"selected-map\":{\"GLOBAL\":\"Proxy\"},\"test-url\":\"https://example.com\"}",
            payload?.setupParamsJson,
        )
        assertNull(
            quickSetupPayloadFromSharedState(
                rawSharedState = "{\"setupParams\":null}",
                homeDir = "/data",
                sdkInt = 37,
            )
        )
    }
}
