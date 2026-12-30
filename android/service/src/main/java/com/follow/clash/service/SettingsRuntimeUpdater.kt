package com.follow.clash.service

import android.content.Context
import android.os.SystemClock
import com.follow.clash.common.GlobalState
import com.follow.clash.core.Core
import com.follow.clash.service.models.SessionState
import com.google.gson.JsonObject
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.withLock
import java.io.File

/** Internal candidate-application, rollback, and selection-commit workflows owned by [SettingsCoordinator]. */
internal object SettingsRuntimeUpdater {
    private val selectionCommitter = SelectionCommitter()

    private fun watchRuntimeCallback(
        context: Context,
        receipt: SettingsFence,
        deadline: Long,
        reply: CompletableDeferred<String?>,
    ): Job = GlobalState.launch {
        delay((deadline - SystemClock.elapsedRealtime()).coerceAtLeast(0L) + 5_000L)
        VpnController.runLock.withLock {
            if (SettingsCoordinator.settingsGate.busy) {
                VpnController.isolateUnconfirmedRuntime(context, receipt)
                reply.complete(null)
            }
        }
    }

    private suspend fun undoRuntimeCommit(
        context: Context,
        request: SettingsRequest,
        candidate: RuntimeCandidate,
        deadline: Long,
        reply: CompletableDeferred<String?>,
        original: CandidateOutcome = CandidateOutcome("commit", "Runtime version was not committed", "failed"),
        expired: Boolean = false,
    ) {
        val gate = SettingsCoordinator.settingsGate
        val versions = SettingsCoordinator.versions(context)
        gate.isolateSelectionRuntime()
        SettingsCoordinator.checkSettings(request, deadline)
        check(candidate.receipt == request.expected)
        val previous = runCatching {
            val image = versions.latest(candidate.image.profileId, candidate.image.owner)
            val active = SettingsCoordinator.activeSetupPayload
            check(image.version == active?.runtimeVersion && versions.baseline() == image.digest)
            image to versions.stage(image)
        }.getOrNull()
        SettingsCoordinator.discardRuntime()
        fun completeReply(fence: SettingsFence?, restored: Boolean) {
            if (expired || fence == null) {
                reply.complete(null)
                return
            }
            val failure = original.copy(rollback = if (restored) "restored" else "failed")
            reply.complete(SettingsCoordinator.encodeSettingsReceipt(fence, failure.message, failure))
        }
        if (previous == null) {
            VpnController.isolateUnconfirmedRuntime(context, request.expected)
            reply.complete(null)
            return
        }
        val (image, staged) = previous
        try {
            versions.requireSelected(image)
            SettingsCoordinator.checkSettings(request, deadline)
            val ticket = gate.begin()
            val expected = request.expected.copy(configRevision = ticket)
            val watchdog = watchRuntimeCallback(context, expected, deadline, reply)
            val data = JsonObject().apply {
                addProperty("stagedName", staged.name)
                addProperty("expectedSha256", image.digest)
                addProperty("setupData", image.setup)
            }.toString()
            try {
                Core.invokeAction(settingsCoreCommand("applyCandidate", data, ticket)) { raw ->
                    GlobalState.launch {
                        VpnController.runLock.withLock {
                            if (!gate.finish(ticket)) return@launch
                            watchdog.cancel()
                            try {
                                versions.requireSelected(image)
                                val replay = candidateOutcome(raw, ticket)
                                val verified = replay?.stage == "applied" &&
                                    versions.baseline() == image.digest &&
                                    (VpnController.activeService?.isOperational() == true) ==
                                    (expected.state == SessionState.RUNNING)
                                SettingsCoordinator.checkSettings(request.copy(expected = expected), deadline)
                                check(verified)
                                val restored = gate.confirmReplay(image, replay, verified)
                                completeReply(expected, restored)
                            } catch (_: Exception) {
                                VpnController.isolateUnconfirmedRuntime(context, expected)
                                reply.complete(null)
                            } finally {
                                staged.delete()
                            }
                        }
                    }
                }
            } catch (error: Exception) {
                gate.finish(ticket)
                watchdog.cancel()
                VpnController.isolateUnconfirmedRuntime(context, expected)
                throw error
            }
        } catch (error: Exception) {
            staged.delete()
            throw error
        }
    }

    suspend fun applyRuntime(
        context: Context,
        request: SettingsRequest,
        deadline: Long,
        reply: CompletableDeferred<String?>,
    ) {
        val gate = SettingsCoordinator.settingsGate
        val versions = SettingsCoordinator.versions(context)
        val root = File(context.filesDir.canonicalPath)
        val id = requireNotNull(request.profileId)
        val owner = requireNotNull(request.profileOwner)
        val fallback = request.operation == "profileFallback"
        val profile = request.operation == "profileSetup" || request.operation == "profileStoppedSync" || fallback
        val input = if (fallback) {
            VpnController.runLock.withLock {
                SettingsCoordinator.admitSettings(context, request, deadline)
                val rejected = requireNotNull(SettingsCoordinator.rejectedRuntime)
                check(rejected.first == request.expected && rejected.second.profileId == id &&
                    rejected.second.owner == owner)
                versions.latest(id, owner).also {
                    if (SettingsCoordinator.listenerFailure == request.expected) {
                        check(it.digest != rejected.second.digest)
                    }
                }
            }
        } else RuntimeImage(id, owner, requireNotNull(request.expectedSha256), requireNotNull(request.setupData))
        val source = if (fallback) null else verifiedSettingsCandidate(root, request)
        val staged = versions.stage(input, source)
        var dispatched = false
        try {
            VpnController.runLock.withLock {
                SettingsCoordinator.admitSettings(context, request, deadline)
                val pending = SettingsCoordinator.pendingRuntime
                val base = versions.baseline()
                request.currentSha256?.let { digest ->
                    if (pending?.receipt == request.expected) {
                        check(pending.baseDigest == base && pending.image.profileId == id && pending.image.owner == owner)
                    }
                    val current = if (pending?.receipt == request.expected) pending.staged else File(root, "config.yaml")
                    verifySettingsDigest(current, digest)
                }
                versions.select(id, owner)
                SettingsCoordinator.checkSettings(request, deadline)
                val indexed = runCatching { versions.indexed(id, owner) }.getOrNull()
                val previous = pending?.image?.takeIf {
                    !it.degraded && it.owner == owner && it.profileId == id && it.digest == input.digest
                } ?: indexed
                val hotBase = if (request.operation == "updateConfig") {
                    check(pending == null && gate.liveOverlay() == null &&
                        indexed != null && request.currentSha256 == base &&
                        indexed.digest == base && indexed.version == SettingsCoordinator.activeSetupPayload?.runtimeVersion)
                    base
                } else null
                val image = if (fallback) input else input.withConfirmedChoices(previous, hotBase)
                SettingsCoordinator.discardRuntime()
                val ticket = gate.begin()
                val expected = request.expected.copy(configRevision = ticket)
                val watchdog = watchRuntimeCallback(context, expected, deadline, reply)
                val data = JsonObject().apply {
                    addProperty("stagedName", staged.name)
                    addProperty("expectedSha256", image.digest)
                    addProperty("setupData", image.setup)
                    if (request.operation == "updateConfig") addProperty("hotData", request.data)
                }.toString()
                try {
                    Core.invokeAction(settingsCoreCommand("applyCandidate", data, ticket)) { raw ->
                        GlobalState.launch {
                            VpnController.runLock.withLock {
                                if (!gate.finish(ticket)) return@launch
                                watchdog.cancel()
                                val outcome = candidateOutcome(raw, ticket)
                                try {
                                    if (expected.sessionId != VpnController.sessionSnapshot.sessionId) {
                                        reply.complete(null)
                                        return@launch
                                    }
                                    if (outcome == null || outcome.rollback == "failed") gate.isolateSelectionRuntime()
                                    checkNotNull(outcome)
                                    if (outcome.stage in setOf("input", "parse") || outcome.rollback == "restored") {
                                        gate.retainSelectionRuntime(request.expected.configRevision)
                                    }
                                    val owned = request.copy(expected = expected)
                                    SettingsCoordinator.checkSettings(owned, deadline)
                                    versions.requireSelected(image)
                                    val candidate = RuntimeCandidate(
                                        image.copy(degraded = outcome.degraded), staged, expected, !profile, base, fallback,
                                    )
                                    if (permitsRuntimeReplay(owned, candidate, outcome)) {
                                        undoRuntimeCommit(context, owned, candidate, deadline, reply, outcome)
                                        return@launch
                                    }
                                    check(outcome.rollback != "failed" || expected.state == SessionState.STOPPED)
                                    if (outcome.stage == "applied") {
                                        val running = expected.state == SessionState.RUNNING
                                        if (running) {
                                            check(VpnController.activeService?.isOperational() == true)
                                            SettingsCoordinator.checkSettings(owned, deadline)
                                        }
                                        SettingsCoordinator.pendingRuntime = candidate
                                        if (running && profile) {
                                            val intent = VpnController.lifecycle.version
                                            val accessOwner = VpnController.lifecycle.currentAccess
                                            val committed = publishProfileWithIpv6(
                                                VpnController.options, request.data,
                                                reconfigure = { VpnController.reconfigurePhysical(context, it, intent, accessOwner).isEmpty() },
                                                publish = {
                                                    SettingsCoordinator.publishRuntime(
                                                        context, VpnController.sessionSnapshot, VpnController.options,
                                                        intent = intent, deadline = deadline,
                                                    )
                                                },
                                                isolate = { VpnController.isolateUnconfirmedRuntime(context, expected) },
                                            )
                                            val after = SettingsCoordinator.currentSettings()
                                            if (committed) {
                                                val receipt = after?.takeIf {
                                                    it.sessionId == expected.sessionId && it.state == expected.state &&
                                                        it.configRevision == expected.configRevision &&
                                                        VpnController.lifecycle.version == intent &&
                                                        !VpnController.isStopBlocked
                                                }
                                                reply.complete(receipt?.let { SettingsCoordinator.encodeSettingsReceipt(it, outcome.message, outcome) })
                                            } else {
                                                val repair = checkNotNull(gate.replayFence(
                                                    expected, VpnController.sessionSnapshot, after, VpnController.isStopBlocked,
                                                ))
                                                undoRuntimeCommit(context, owned.copy(expected = repair), candidate.copy(receipt = repair), deadline, reply)
                                            }
                                            return@launch
                                        }
                                        if (expected.state == SessionState.STOPPED && !outcome.degraded) {
                                            SettingsCoordinator.pendingRuntime = candidate.promoteStopped(
                                                versions, owned, outcome,
                                            ) {
                                                runCatching {
                                                    SettingsCoordinator.checkSettings(owned, deadline)
                                                    versions.requireSelected(candidate.image)
                                                    true
                                                }.getOrDefault(false)
                                            }
                                        }
                                    } else if (permitsProfileRetry(owned, outcome)) {
                                        SettingsCoordinator.rejectedRuntime = expected to image
                                    }
                                    reply.complete(SettingsCoordinator.encodeSettingsReceipt(expected, outcome.message, outcome))
                                } catch (_: Exception) {
                                    SettingsCoordinator.discardRuntime()
                                    if (outcome == null || outcome.stage == "applied" || outcome.rollback == "failed") {
                                        val repair = gate.replayFence(
                                            expected, VpnController.sessionSnapshot, SettingsCoordinator.currentSettings(),
                                            VpnController.isStopBlocked,
                                        )
                                        if (repair != null && !restorePending(root)) {
                                            try {
                                                undoRuntimeCommit(
                                                    context, request.copy(expected = repair, operation = "profileSetup"),
                                                    RuntimeCandidate(image, staged, repair, false, base, fallback),
                                                    SystemClock.elapsedRealtime() + 30_000L, reply, expired = true,
                                                )
                                                return@launch
                                            } catch (_: Exception) {
                                            }
                                        }
                                        VpnController.isolateUnconfirmedRuntime(context, expected)
                                    }
                                    reply.complete(null)
                                } finally {
                                    if (SettingsCoordinator.pendingRuntime?.staged != staged) staged.delete()
                                }
                            }
                        }
                    }
                    dispatched = true
                } catch (failure: Exception) {
                    gate.finish(ticket)
                    watchdog.cancel()
                    VpnController.isolateUnconfirmedRuntime(context, expected)
                    throw failure
                }
            }
        } finally {
            if (!dispatched) staged.delete()
        }
    }

    suspend fun submitSelection(context: Context, request: SettingsRequest, deadline: Long): String? {
        val gate = SettingsCoordinator.settingsGate
        val receipt = VpnController.runLock.withLock {
            SettingsCoordinator.admitSettings(context, request, deadline)
            val fence = request.expected
            val id = requireNotNull(request.profileId)
            val owner = requireNotNull(request.profileOwner)
            val pending = SettingsCoordinator.pendingRuntime
            if (pending != null) check(!pending.needsSync && pending.receipt == fence)
            val versions = SettingsCoordinator.versions(context)
            val indexed = runCatching { versions.indexed(id, owner) }.getOrNull()
            val overlay = if (pending == null) gate.liveOverlay() else null
            val image = pending?.selectionImage ?: overlay ?: requireNotNull(indexed)
            check(image.profileId == id && image.owner == owner)
            val durable = if (overlay == null) image.durableSelectionBase(indexed) else null
            val active = SettingsCoordinator.activeSetupPayload
            if (pending == null && overlay == null) check(active?.runtimeVersion == image.version)
            fun owned() = runCatching {
                SettingsCoordinator.checkSettings(request, deadline)
                versions.requireSelected(image)
                true
            }.getOrDefault(false)
            if (!owned()) return@withLock null
            if (request.operation == "selectionSnapshot") {
                return@withLock SettingsReceipt(
                    fence, "", "selected", selection = image.confirmedChoices(),
                    sequenceFloor = selectionCommitter.floor(fence), degraded = image.degraded,
                )
            }
            val intent = SelectionIntent.parse(request.data)
            selectionCommitter.submit(
                fence, image, intent, request.operation == "selectionStatus", ::owned,
                core = { command, epoch, write ->
                    observeSelection(command, image.digest, epoch, write, image.degraded) { data, callback ->
                        Core.invokeAction(data) { callback(it) }
                    }
                },
                persist = { next ->
                    runCatching {
                        check(owned())
                        if (durable != null) {
                            val confirmed = if (pending == null) next else durable.selected(intent)
                            versions.updateSelection(durable, confirmed) { owned() }
                            if (active != null && active.runtimeVersion == durable.version) {
                                SettingsCoordinator.activeSetupPayload = confirmed.payload(active.initParamsJson)
                            }
                        }
                        if (pending != null) SettingsCoordinator.pendingRuntime = pending.withSelection(next)
                        else if (next.degraded) gate.publishSelectionRuntime(next)
                        true
                    }.getOrDefault(false)
                },
            )?.takeIf { owned() }?.copy(degraded = image.degraded)
        } ?: return null
        return SettingsCoordinator.gson.toJson(receipt)
    }
}
