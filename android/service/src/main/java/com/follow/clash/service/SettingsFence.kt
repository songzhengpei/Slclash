package com.follow.clash.service

import androidx.annotation.Keep
import com.follow.clash.service.models.SessionSnapshot
import com.follow.clash.service.models.SessionState
import com.google.gson.JsonObject
import com.google.gson.JsonParser
import com.google.gson.stream.JsonReader
import java.io.StringReader
import java.io.File
import java.security.MessageDigest
import java.util.UUID
import java.util.concurrent.atomic.AtomicLong

@Keep
internal data class SettingsFence(
    val sessionId: Long,
    val state: String,
    val epoch: String,
    val configRevision: String,
)

@Keep
internal data class SettingsRequest(
    val expected: SettingsFence,
    val operation: String,
    val data: String,
    val stagedName: String? = null,
    val expectedSha256: String? = null,
    val currentSha256: String? = null,
    val profileId: Long? = null,
    val profileOwner: String? = null,
    val setupData: String? = null,
)

@Keep
internal data class SettingsReceipt(
    val fence: SettingsFence?,
    val message: String,
    val stage: String? = null,
    val rollback: String? = null,
    val listenerFailureRevision: String? = null,
    val degraded: Boolean = false,
    val operationId: String? = null,
    val selection: String? = null,
    val sequenceFloor: Long? = null,
    val vpn: Map<String, Any>? = null,
)

// All reads and mutations except sessionChanged() run under State.runLock.
// Retain a pending Go operation across RemoteService recreation in the same
// process. Only its own callback may release it, even after a caller timeout.
internal class SettingsGate {
    private val transitions = AtomicLong()
    private var revision = UUID.randomUUID().toString()
    private var pending: String? = null
    private var cold = true

    // Process-owned like this gate. Service rebinds must not delete a cache
    // still in use by a Go fetcher in the same process.
    fun claimColdCleanup(): Boolean = cold.also { cold = false }
    // A permitted empty-group fallback may run a different document than
    // the recovery archive. Retain that identity across service recreation
    // in this process only, under the same mutex as the configuration gate.
    private var overlay: Pair<String, RuntimeImage>? = null
    private var selectionUnknown = false

    // A failed rollback can leave Go on the same digest with a different
    // provider set. No durable choice is safe until activation is confirmed.
    fun isolateSelectionRuntime() {
        overlay = null
        selectionUnknown = true
    }

    fun confirmReplay(image: RuntimeImage, replay: CandidateOutcome?, operational: Boolean): Boolean {
        if (replay?.stage != "applied" || !operational) {
            isolateSelectionRuntime()
            return false
        }
        publishSelectionRuntime(image.copy(degraded = replay.degraded))
        return !replay.degraded
    }

    fun publishSelectionRuntime(applied: RuntimeImage?) {
        // A provider may disappear with identical YAML and setup bytes.
        selectionUnknown = false
        overlay = applied?.takeIf { it.degraded }?.let { revision to it }
    }

    fun liveOverlay(): RuntimeImage? {
        check(!selectionUnknown && !busy)
        return overlay?.let {
            check(it.first == revision)
            it.second
        }
    }

    fun retainSelectionRuntime(previous: String) {
        overlay?.takeIf { it.first == previous }?.let { overlay = revision to it.second }
    }

    val busy get() = pending != null

    fun sessionChanged() { transitions.incrementAndGet() }

    // A lost acknowledgement revokes publication, not responsibility for
    // the installed runtime. Only the same physical session and exact Go
    // revision may be isolated. A stop/revoke owns its own cleanup.
    fun ownsRuntimeRepair(receipt: SettingsFence, snapshot: SessionSnapshot, blocked: Boolean): Boolean =
        !blocked && revision == receipt.configRevision &&
            receipt.sessionId > 0L && receipt.sessionId == snapshot.sessionId &&
            receipt.state in setOf(SessionState.RUNNING, SessionState.PAUSED) &&
            snapshot.state in setOf(SessionState.RUNNING, SessionState.PAUSED)

    // Internal replay may follow a pause or a harmless intent change. It
    // never renews the caller's authority and never crosses an incarnation.
    fun replayFence(
        receipt: SettingsFence, snapshot: SessionSnapshot, current: SettingsFence?, blocked: Boolean,
    ): SettingsFence? = current?.takeIf {
        !busy && ownsRuntimeRepair(receipt, snapshot, blocked) &&
            it.configRevision == revision && it.sessionId == snapshot.sessionId &&
            it.state == snapshot.state && it.epoch.substringBefore(':') == receipt.epoch.substringBefore(':')
    }

    fun read(snapshot: SessionSnapshot, instance: String, intent: Long): SettingsFence? {
        if (busy) return null
        return SettingsFence(
            snapshot.sessionId, snapshot.state,
            "$instance:${transitions.get()}:$intent", revision,
        )
    }

    fun permits(request: SettingsRequest, current: SettingsFence?, blocked: Boolean): Boolean {
        if (busy || current == null || request.expected != current) return false
        if (request.operation.isSelectionCommand()) {
            return current.state == SessionState.STOPPED ||
                (!blocked && current.sessionId > 0L &&
                    current.state in setOf(SessionState.RUNNING, SessionState.PAUSED))
        }
        if (request.operation == "profileFallback" || request.operation == "profileStoppedSync") {
            return current.state == SessionState.STOPPED
        }
        if (request.operation == "profileSetup" && current.state == SessionState.STOPPED) return true
        if (blocked || current.sessionId <= 0L) return false
        return current.state == SessionState.RUNNING ||
            (request.operation == "profileSetup" && current.state == SessionState.PAUSED)
    }

    fun begin(): String {
        check(!busy)
        cold = false
        revision = UUID.randomUUID().toString()
        pending = revision
        return revision
    }

    fun finish(ticket: String): Boolean {
        if (pending != ticket) return false
        pending = null
        return true
    }
}

private val candidateName = Regex("""\.settings-[0-9a-f]{32}\.yaml""")
private val digestText = Regex("""[0-9a-f]{64}""")

// Hash outside the lifecycle mutex. A private, one-use name is never recycled
// by Dart. Rename in the same directory only after rechecking the live fence.
internal fun verifiedSettingsCandidate(root: File, request: SettingsRequest): File {
    val name = requireNotNull(request.stagedName)
    val digest = requireNotNull(request.expectedSha256)
    require(candidateName.matches(name) && digestText.matches(digest))
    val file = File(root.canonicalFile, name)
    verifySettingsDigest(file, digest)
    return file
}

internal fun verifySettingsDigest(file: File, digest: String) {
    require(file.length() > 0 && settingsDigest(file) == digest)
}

internal fun settingsDigest(file: File): String {
    require(file.canonicalFile == file && file.isFile)
    val sha = MessageDigest.getInstance("SHA-256")
    file.inputStream().buffered().use { input ->
        val buffer = ByteArray(64 * 1024)
        while (true) {
            val read = input.read(buffer)
            if (read < 0) break
            sha.update(buffer, 0, read)
        }
    }
    return sha.digest().joinToString("") { "%02x".format(it) }
}

internal fun isCoreConfigMutation(payload: String): Boolean = runCatching {
    JsonReader(StringReader(payload)).use { reader ->
        reader.beginObject()
        while (reader.hasNext()) {
            if (reader.nextName() == "method") {
                return@use when (reader.nextString()) {
                    "setupConfig", "applyCandidate", "updateConfig", "shutdown", "initClash",
                    "selectionCommit", "changeProxy", "unfixProxy" -> true
                    else -> false
                }
            }
            reader.skipValue()
        }
        false
    }
}.getOrDefault(true)

internal fun settingsCoreCommand(method: String, data: String, id: String) =
    JsonObject().apply {
        addProperty("id", id)
        addProperty("method", method)
        addProperty("data", data)
    }.toString()

internal fun settingsCoreMessage(raw: String?, id: String, method: String): String? = runCatching {
    val reply = JsonParser.parseString(raw).asJsonObject
    require(reply.get("id").asString == id && reply.get("method").asString == method)
    require(reply.get("code").asInt == 0 && reply.get("data").asJsonPrimitive.isString)
    reply.get("data").asString
}.getOrNull()
