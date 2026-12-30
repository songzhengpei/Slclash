package com.follow.clash.service

import com.follow.clash.service.models.ServiceErrorCode
import com.follow.clash.service.models.SessionState
import com.google.gson.JsonObject
import com.google.gson.JsonParser
import java.io.File
import java.io.FileOutputStream
import java.security.MessageDigest
import java.util.UUID

private val ownerFormat = Regex("[a-f0-9]{32}")
private val shaFormat = Regex("[a-f0-9]{64}")

internal data class QuickSetupPayload(
    val initParamsJson: String,
    val setupParamsJson: String,
    val runtimeVersion: String? = null,
)

internal data class RuntimeImage(
    val profileId: Long,
    val owner: String,
    val digest: String,
    val setup: String,
    val degraded: Boolean = false,
) {
    init {
        require(profileId >= 0 && ownerFormat.matches(owner) && shaFormat.matches(digest))
        require(JsonParser.parseString(setup).isJsonObject)
    }

    // Bind profile, source lifetime, runtime bytes and selection parameters.
    val version get() = "$profileId:$owner:$digest:" + MessageDigest.getInstance("SHA-256")
        .digest(setup.toByteArray()).joinToString("") { "%02x".format(it) }

    fun payload(init: String) = QuickSetupPayload(init, setup, version)
}

internal fun QuickSetupPayload.versionedImage(): RuntimeImage {
    val parts = requireNotNull(runtimeVersion).split(':')
    require(parts.size == 4)
    return RuntimeImage(parts[0].toLong(), parts[1], parts[2], setupParamsJson).also {
        check(it.version == runtimeVersion)
    }
}

// Advertise support for a degraded success without changing the version,
// checkpoint or the legacy quick-setup contract.
internal fun QuickSetupPayload.setupWithTicket(ticket: String): String =
    if (runtimeVersion == null) setupParamsJson
    else JsonParser.parseString(setupParamsJson).asJsonObject.apply {
        addProperty("slclash-degraded-ticket", ticket)
    }.toString()

internal fun QuickSetupPayload.degradedReply(message: String?, ticket: String): RuntimeImage? =
    if (runtimeVersion != null && message == "slclash-degraded:$ticket")
        versionedImage().copy(degraded = true)
    else null

internal data class CandidateOutcome(
    val stage: String,
    val message: String,
    val rollback: String,
    val degraded: Boolean = false,
)

internal fun candidateOutcome(raw: String?, ticket: String): CandidateOutcome? = runCatching {
    val reply = settingsCoreMessage(raw, ticket, "applyCandidate") ?: return null
    val data = JsonParser.parseString(reply).asJsonObject
    val stage = data.get("stage").asString
    val message = data.get("message").asString
    val rollback = data.get("rollback").asString
    require(stage in setOf("applied", "input", "parse", "dependencies", "listeners"))
    require(rollback in setOf("none", "restored", "failed"))
    require((stage == "applied") == message.isEmpty())
    require(stage != "applied" || rollback == "none")
    val degraded = data.get("degraded")?.let {
        require(it.isJsonPrimitive && it.asJsonPrimitive.isBoolean)
        it.asBoolean
    } ?: false
    require(!degraded || stage == "applied")
    CandidateOutcome(stage, message, rollback, degraded)
}.getOrNull()

// The immutable bytes and setup are separate from the current selector.
// Startup never infers a successful version by scanning candidate files.
internal class RuntimeVersions(
    private val home: File,
    private val root: File,
    private val replace: (File, File) -> Unit = { from, to -> check(from.renameTo(to)) },
) {
    val managed get() = requested.exists() || root.listFiles()?.isNotEmpty() == true
    private val compatibility get() = File(home, "config.yaml")
    private val requested get() = File(root, "requested")
    private val journal get() = File(root, "publishing.json")
    private val backup get() = File(home, ".runtime-previous")

    // This record exists only between the two file replacements and durable
    // checkpoint acknowledgement. Never use an ungranted preference as proof.
    fun recover(grantedVersion: String?) {
        if (!journal.exists()) return
        val record = JsonParser.parseString(journal.readText()).asJsonObject
        val id = record.get("id").asLong
        val version = record.get("version").asString
        require(id >= 0 && version.startsWith("$id:"))
        if (grantedVersion != version) {
            val index = confirmed(id)
            val old = record.get("previousIndex")?.asString
            if (old == null) check(!index.exists() || index.delete())
            else atomic(index) { it.write(old.toByteArray()) }
            val digest = record.get("previousDigest")?.asString
            if (record.get("selectionOnly")?.asBoolean == true) {
                check(digest == null)
            } else if (digest == null) check(!compatibility.exists() || compatibility.delete())
            else {
                check(settingsDigest(backup) == digest)
                copy(backup, compatibility)
            }
        }
        check(journal.delete())
        backup.delete()
    }
    private fun directory(id: Long) = File(root, id.toString())
    private fun confirmed(id: Long) = File(directory(id), "confirmed.json")
    private fun archive(image: RuntimeImage) = File(directory(image.profileId), image.owner + "." + image.digest + ".yaml")

    fun validateOwner(id: Long, owner: String) {
        require(id >= 0 && ownerFormat.matches(owner))
        val source = File(home, ".runtime-owners/$id")
        check(source.canonicalFile == source && source.length() == 32L && source.readText() == owner)
    }

    fun baseline(): String = if (compatibility.exists()) settingsDigest(compatibility) else ""

    private fun atomic(target: File, guard: () -> Unit = {}, write: (FileOutputStream) -> Unit) {
        val parent = requireNotNull(target.parentFile)
        check(parent.mkdirs() || parent.isDirectory)
        val temporary = File.createTempFile(".runtime-", ".tmp", parent)
        try {
            temporary.outputStream().use { out ->
                write(out)
                out.fd.sync()
            }
            guard()
            replace(temporary, target)
        } finally {
            temporary.delete()
        }
    }

    private fun copy(source: File, target: File) =
        atomic(target) { out -> source.inputStream().use { it.copyTo(out) } }

    private fun isDefinitelyAbsent(file: File): Boolean {
        if (file.exists()) return false
        val parent = file.parentFile ?: return true
        if (!parent.exists()) return true
        if (!parent.isDirectory || parent.canonicalFile != parent) return false
        val entries = parent.list() ?: return false
        return file.name !in entries
    }

    private fun activeOrPendingProfileIds(): Set<Long> = buildSet {
        SettingsCoordinator.pendingRuntime?.image?.profileId?.let(::add)
        SettingsCoordinator.rejectedRuntime?.second?.profileId?.let(::add)
        SettingsCoordinator.activeSetupPayload?.runtimeVersion?.substringBefore(':')?.toLongOrNull()?.let(::add)
    }

    // Mark even a rejected profile switch. A tile or sticky restart may not
    // silently start the previous subscription after the user requested B.
    fun select(
        id: Long,
        owner: String,
        protectedIds: Set<Long> = activeOrPendingProfileIds(),
    ) {
        validateOwner(id, owner)
        val restoreAbsent = isDefinitelyAbsent(File(home, ".restore-pending"))
        // Only remove archives whose source lifetime has definitely ended.
        root.listFiles()?.forEach { dir ->
            val key = dir.name.toLongOrNull() ?: return@forEach
            if (key < 0 || dir.name != key.toString()) return@forEach
            if (!dir.isDirectory || dir.canonicalFile != dir) return@forEach
            val token = File(home, ".runtime-owners/$key")
            if (isDefinitelyAbsent(token)) {
                val canCleanupOrphan = key != id &&
                    restoreAbsent &&
                    key !in protectedIds &&
                    isDefinitelyAbsent(File(home, ".source-pending-v1/$key"))
                if (canCleanupOrphan) {
                    dir.listFiles()?.forEach { item ->
                        if (item.isFile && item.canonicalFile == item) item.delete()
                    }
                    if (dir.list()?.isEmpty() == true) dir.delete()
                    val generation = File(home, ".provider-generations/$key")
                    if (generation.isFile && generation.canonicalFile == generation) generation.delete()
                }
                return@forEach
            }
            val currentOwner = runCatching { token.readText() }.getOrNull()
                ?.takeIf(ownerFormat::matches) ?: return@forEach
            dir.listFiles()?.forEach { item ->
                if (item.name.endsWith(".yaml") && item.name.substringBefore('.') != currentOwner) item.delete()
                if (item.name == "confirmed.json" && runCatching {
                    JsonParser.parseString(item.readText()).asJsonObject.get("owner").asString != currentOwner
                }.getOrDefault(false)) item.delete()
            }
            if (dir.list()?.isEmpty() == true) dir.delete()
        }
        val tag = "$id:$owner"
        if (!requested.isFile || requested.readText() != tag) {
            atomic(requested) { it.write(tag.toByteArray()) }
        }
    }

    fun requireSelected(image: RuntimeImage) {
        validateOwner(image.profileId, image.owner)
        check(requested.readText() == "${image.profileId}:${image.owner}")
    }

    fun latest(id: Long, owner: String? = null): RuntimeImage =
        indexed(id, owner).also { verifySettingsDigest(archive(it), it.digest) }

    // An active Go digest proves the installed bytes. A selection changes
    // only setup, so neither read nor duplicate a multi-MB archive per tap.
    fun indexed(id: Long, owner: String?): RuntimeImage {
        val raw = JsonParser.parseString(confirmed(id).readText()).asJsonObject
        val image = RuntimeImage(
            id, raw.get("owner").asString, raw.get("digest").asString, raw.get("setup").asString,
            raw.get("degraded")?.asBoolean ?: false,
        )
        check(raw.get("version").asString == image.version && (owner == null || owner == image.owner))
        requireSelected(image)
        return image
    }

    fun updateSelection(before: RuntimeImage, next: RuntimeImage, bind: () -> Boolean) {
        check(before.copy(setup = next.setup) == next && !journal.exists())
        check(indexed(before.profileId, before.owner) == before)
        val index = confirmed(before.profileId)
        val original = index.readText()
        val replacement = JsonParser.parseString(original).asJsonObject.apply {
            addProperty("previousVersion", before.version)
            addProperty("version", next.version)
            addProperty("setup", next.setup)
        }
        val undo = JsonObject().apply {
            addProperty("id", before.profileId)
            addProperty("selectionOnly", true)
            addProperty("version", next.version)
            addProperty("previousIndex", original)
        }
        atomic(journal) { it.write(undo.toString().toByteArray()) }
        try {
            atomic(index, { requireSelected(before) }) { it.write(replacement.toString().toByteArray()) }
            requireSelected(next)
            check(bind()) { "Selection checkpoint not acknowledged" }
        } catch (failure: Throwable) {
            runCatching { recover(null) }.onFailure { failure.addSuppressed(it) }
            throw failure
        }
        journal.delete()
    }

    // This one-use name belongs to native code. Dart may time out and delete
    // its own staging file without invalidating an in-flight Go parser.
    fun stage(image: RuntimeImage, source: File? = null): File {
        validateOwner(image.profileId, image.owner)
        val file = File(home, ".settings-" + UUID.randomUUID().toString().replace("-", "") + ".yaml")
        try {
            copy(source ?: archive(image), file)
            verifySettingsDigest(file, image.digest)
            return file
        } catch (failure: Throwable) {
            file.delete()
            throw failure
        }
    }

    fun promote(image: RuntimeImage, staged: File, expectedBase: String? = null, bind: () -> Boolean = { true }) {
        requireSelected(image)
        verifySettingsDigest(staged, image.digest)
        val next = archive(image)
        val index = confirmed(image.profileId)
        val previous = runCatching { latest(image.profileId) }.getOrNull()
        copy(staged, next)
        verifySettingsDigest(next, image.digest)
        val record = JsonObject().apply {
            addProperty("owner", image.owner)
            addProperty("digest", image.digest)
            addProperty("version", image.version)
            addProperty("setup", image.setup)
            addProperty("degraded", image.degraded)
            // Evidence for cold cleanup only. Missing evidence retains caches.
            val generation = File(home, ".provider-generations/${image.profileId}")
            if (generation.isFile && generation.length() == 32L && generation.canonicalFile == generation) {
                generation.readText().takeIf(ownerFormat::matches)?.let { addProperty("cacheGeneration", it) }
            }
            // The last two acknowledged generations are the only legal
            // checkpoint targets. A failed commit can leave orphan bytes and
            // even a new in-memory SharedPreferences value under the old grant.
            previous?.let { addProperty("previousVersion", it.version) }
        }
        requireSelected(image)
        // Preserve the previous committed state until the matching checkpoint
        // has been acknowledged. A crash may leave config.yaml newer than the
        // checkpoint, but recovery reads its immutable archive first.
        check(!journal.exists())
        val oldIndex = if (index.isFile) index.readBytes() else null
        val oldConfig = if (compatibility.isFile) {
            copy(compatibility, backup)
            backup
        } else null
        var written = false
        var indexed = false
        try {
            val undo = JsonObject().apply {
                addProperty("id", image.profileId)
                addProperty("version", image.version)
                oldIndex?.let { addProperty("previousIndex", String(it, Charsets.UTF_8)) }
                oldConfig?.let { addProperty("previousDigest", settingsDigest(it)) }
            }
            atomic(journal) { it.write(undo.toString().toByteArray()) }
            atomic(compatibility, guard = {
                requireSelected(image)
                check(expectedBase == null || baseline() == expectedBase)
            }) { out -> next.inputStream().use { it.copyTo(out) } }
            written = true
            requireSelected(image)
            atomic(index) { it.write(record.toString().toByteArray()) }
            indexed = true
            requireSelected(image)
            check(bind()) { "Runtime checkpoint not acknowledged" }
        } catch (failure: Throwable) {
            if (indexed) runCatching {
                if (oldIndex == null) check(index.delete())
                else atomic(index) { it.write(oldIndex) }
            }.onFailure { failure.addSuppressed(it) }
            if (written) runCatching {
                if (oldConfig == null) check(compatibility.delete())
                else copy(oldConfig, compatibility)
            }.onFailure { failure.addSuppressed(it) }
            if (failure.suppressed.isEmpty()) journal.delete()
            throw failure
        } finally {
            if (!journal.exists()) oldConfig?.delete()
        }
        if (journal.delete()) oldConfig?.delete()
        // Retain the predecessor until a later commit. The checkpoint can
        // still refer to it if the process died between the two commits.
        val keep = setOfNotNull(next.name, previous?.let { archive(it).name })
        directory(image.profileId).listFiles()?.forEach {
            if (it.name.endsWith(".yaml") && it.name !in keep) it.delete()
        }
    }

    // Explicit Android starts use the persisted profile identity. Sticky VPN
    // recovery pins the exact version and the original quick-setup arguments.
    // A paused service may survive a successful import without Flutter ever
    // activating the replacement. Check ownership before opening listeners.
    fun mayActivate(candidate: RuntimeImage?, active: QuickSetupPayload?, restoring: Boolean): Boolean {
        if (restoring) return false
        return runCatching {
            when {
                candidate != null -> requireSelected(candidate)
                active?.runtimeVersion != null -> {
                    val image = active.versionedImage()
                    requireSelected(image)
                    val index = JsonParser.parseString(confirmed(image.profileId).readText()).asJsonObject
                    check(index.get("owner").asString == image.owner)
                    check(index.get("version").asString == active.runtimeVersion ||
                        index.get("previousVersion")?.asString == active.runtimeVersion)
                }
                else -> check(!managed && !File(home, ".provider-generations").exists())
            }
            true
        }.getOrDefault(false)
    }

    fun prepare(payload: QuickSetupPayload, explicitId: Long? = null): QuickSetupPayload {
        val token = payload.runtimeVersion
        if (!requested.exists() && token == null) {
            check(!root.exists() || root.listFiles().orEmpty().isEmpty())
            // An imported source has no authority to use pre-import config.yaml.
            check(!File(home, ".provider-generations").exists())
            // Legacy payloads have no document identity. Keep the original
            // subscription and other arguments, but never force stale groups.
            val legacy = JsonParser.parseString(payload.setupParamsJson).asJsonObject
            if (!legacy.has("selected-map") && !legacy.has("selection-revisions")) return payload
            legacy.remove("selected-map")
            legacy.remove("selection-revisions")
            return payload.copy(setupParamsJson = legacy.toString())
        }
        val image = if (token == null) {
            latest(requireNotNull(explicitId))
        } else {
            payload.versionedImage().also {
                requireSelected(it)
                val index = JsonParser.parseString(confirmed(it.profileId).readText()).asJsonObject
                check(index.get("owner").asString == it.owner)
                check(index.get("version").asString == token || index.get("previousVersion")?.asString == token)
                verifySettingsDigest(archive(it), it.digest)
            }
        }
        copy(archive(image), compatibility)
        return image.payload(payload.initParamsJson)
    }
}

/** A Go receipt is permission to try activation, not a durable success. */
internal data class RuntimeCandidate(
    val image: RuntimeImage,
    val staged: File,
    val receipt: SettingsFence,
    val needsSync: Boolean,
    val baseDigest: String? = null,
    val fallback: Boolean = false,
    private val temporary: RuntimeImage? = null,
) {
    // Before listener confirmation a degraded image can still become the
    // first recovery archive. Keep temporary taps outside its setup bytes.
    val selectionImage get() = temporary ?: image

    fun withSelection(next: RuntimeImage): RuntimeCandidate =
        if (image.degraded) copy(temporary = next) else copy(image = next)

    fun publish(
        versions: RuntimeVersions,
        revision: String,
        sync: Boolean,
        listening: Boolean,
        owned: () -> Boolean,
        checkpoint: (RuntimeImage) -> Boolean,
    ) {
        check(receipt.configRevision == revision && sync == needsSync && listening && owned())
        // Explicit empty-provider fallback can run now. It must never evict
        // a complete, recoverable image of this same subscription.
        val durable = if (image.degraded) {
            runCatching { versions.latest(image.profileId, image.owner) }.getOrNull()
                ?.takeUnless { it.degraded } ?: image
        } else image
        val source = if (durable === image) staged else versions.stage(durable)
        try {
            versions.promote(durable, source, baseDigest) { owned() && checkpoint(durable) }
        } finally {
            if (source != staged) source.delete()
        }
    }
}

internal fun shouldPromoteStoppedCandidate(
    request: SettingsRequest,
    outcome: CandidateOutcome,
    hasConfirmed: Boolean,
): Boolean =
    request.expected.state == SessionState.STOPPED &&
        outcome.stage == "applied" &&
        !outcome.degraded &&
        when (request.operation) {
            "profileStoppedSync" -> true
            "profileSetup" -> !hasConfirmed
            else -> false
        }

internal fun RuntimeCandidate.promoteStopped(
    versions: RuntimeVersions,
    request: SettingsRequest,
    outcome: CandidateOutcome,
    bind: () -> Boolean = { true },
): RuntimeCandidate {
    val hasConfirmed = runCatching { versions.latest(image.profileId, image.owner) }.getOrNull() != null
    if (!shouldPromoteStoppedCandidate(request, outcome, hasConfirmed)) return this
    versions.promote(image, staged, baseDigest, bind)
    return copy(baseDigest = image.digest)
}

internal fun permitsProfileRetry(request: SettingsRequest, outcome: CandidateOutcome) =
    request.operation == "profileSetup" && request.expected.state == SessionState.STOPPED &&
        outcome.stage in setOf("input", "parse", "dependencies", "listeners")

internal fun permitsListenerRetry(
    candidate: RuntimeCandidate,
    fence: SettingsFence,
    errorCode: String?,
    cleanupConfirmed: Boolean,
    stillOwned: Boolean,
    confirmed: RuntimeImage,
): Boolean =
    errorCode == ServiceErrorCode.PROXY_LISTENER_START_FAILED && cleanupConfirmed && stillOwned &&
        !candidate.needsSync && !candidate.fallback && candidate.receipt.state == SessionState.STOPPED &&
        fence.state == SessionState.STOPPED && fence.configRevision == candidate.receipt.configRevision &&
        candidate.image.profileId == confirmed.profileId && candidate.image.owner == confirmed.owner &&
        candidate.image.digest != confirmed.digest

internal fun permitsRuntimeReplay(
    request: SettingsRequest,
    candidate: RuntimeCandidate,
    outcome: CandidateOutcome,
): Boolean =
    request.expected == candidate.receipt && request.expected.state == SessionState.RUNNING &&
        request.profileId == candidate.image.profileId && request.profileOwner == candidate.image.owner &&
        request.operation in setOf("profileSetup", "setupConfig", "updateConfig") &&
        outcome.rollback == "failed" && outcome.stage in setOf("dependencies", "listeners")
