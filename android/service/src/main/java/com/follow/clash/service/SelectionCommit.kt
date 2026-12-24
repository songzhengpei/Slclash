package com.follow.clash.service

import com.google.gson.JsonObject
import com.google.gson.JsonParser
import java.util.UUID
import java.util.concurrent.atomic.AtomicLong
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withTimeoutOrNull
import kotlin.coroutines.resume

internal fun String.isSelectionCommand() =
    this == "selection" || this == "selectionStatus" || this == "selectionSnapshot"

internal data class SelectionIntent(val id: String, val group: String, val choice: String, val seq: Long,
                                    val restoreDefault: Boolean = false) {
    init {
        require(!restoreDefault || choice.isEmpty())
        require(id.matches(Regex("[0-9a-f]{32}")) && group.isNotEmpty() && seq > 0)
    }

    companion object {
        fun parse(data: String): SelectionIntent {
            val json = JsonParser.parseString(data).asJsonObject
            fun string(key: String) = json.getAsJsonPrimitive(key).also { require(it.isString) }.asString
            return SelectionIntent(string("id"), string("group"), string("choice"), json.get("seq").asLong,
                json.get("restoreDefault")?.let { require(it.asJsonPrimitive.isBoolean); it.asBoolean } ?: false)
        }
    }
}

private fun JsonObject.mapOrEmpty(key: String) = get(key)?.takeUnless { it.isJsonNull }?.asJsonObject
    ?: JsonObject().also { add(key, it) }

internal fun RuntimeImage.selected(intent: SelectionIntent): RuntimeImage {
    val data = JsonParser.parseString(setup).asJsonObject
    val revisions = data.mapOrEmpty("selection-revisions")
    val previous = revisions.entrySet().maxOfOrNull { it.value.asLong } ?: 0L
    require(previous in 0 until Long.MAX_VALUE)
    revisions.addProperty(intent.group, previous + 1L)
    data.mapOrEmpty("selected-map").addProperty(intent.group, intent.choice)
    return copy(setup = data.toString())
}

// Only selections with a matching document, source lifetime and explicit
// confirmation may supersede a stale Flutter projection after process death.
internal fun RuntimeImage.withConfirmedChoices(
    previous: RuntimeImage?,
    verifiedHotBase: String? = null,
): RuntimeImage {
    val current = JsonParser.parseString(setup).asJsonObject
    current.remove("selection-revisions")
    if (previous != null && !previous.degraded && profileId == previous.profileId && owner == previous.owner &&
        (digest == previous.digest || verifiedHotBase == previous.digest)
    ) {
        val prior = JsonParser.parseString(previous.setup).asJsonObject
        prior.getAsJsonObject("selection-revisions")?.let { revisions ->
            for (name in revisions.keySet()) {
                current.mapOrEmpty("selected-map").add(name, prior.getAsJsonObject("selected-map").get(name))
            }
            current.add("selection-revisions", revisions)
        }
    }
    return copy(setup = current.toString())
}

// A pending profile may share bytes with a confirmed one but have different
// setup metadata. Change just the group in the archive, never publish pending
// options or a different document before the listener is verified.
internal fun RuntimeImage.durableSelectionBase(index: RuntimeImage?): RuntimeImage? =
    index?.takeIf {
        !degraded && it.profileId == profileId && it.owner == owner && it.digest == digest
    }

internal fun RuntimeImage.confirmedChoices(): String {
    val data = JsonParser.parseString(setup).asJsonObject
    val result = JsonObject()
    data.mapOrEmpty("selection-revisions").keySet().forEach { name ->
        result.add(name, data.getAsJsonObject("selected-map").get(name))
    }
    return result.toString()
}

internal data class SelectionObservation(
    val stage: String,
    val epoch: Long,
    val operationId: String,
    val selection: String,
    val message: String,
    val selector: Boolean = false,
)

private val selectionOrder = AtomicLong()

internal suspend fun observeSelection(
    intent: SelectionIntent,
    digest: String,
    epoch: Long,
    write: Boolean,
    temporary: Boolean = false,
    invoke: (String, (String?) -> Unit) -> Unit,
): SelectionObservation? {
    val ticket = UUID.randomUUID().toString()
    val data = JsonObject().apply {
        addProperty("group", intent.group)
        addProperty("choice", intent.choice)
        if (intent.restoreDefault) addProperty("restoreDefault", true)
        addProperty("id", intent.id)
        addProperty("digest", digest)
        addProperty("epoch", epoch)
        addProperty("order", selectionOrder.incrementAndGet())
        addProperty("write", write)
        addProperty("temporary", temporary)
    }.toString()
    val method = "selectionCommit"
    val response = withTimeoutOrNull(1_200L) {
        suspendCancellableCoroutine<String?> { continuation ->
            invoke(settingsCoreCommand(method, data, ticket)) {
                if (continuation.isActive) continuation.resume(it)
            }
        }
    }
    return runCatching {
        val raw = settingsCoreMessage(response, ticket, method) ?: return null
        val json = JsonParser.parseString(raw).asJsonObject
        SelectionObservation(
            json.get("stage").asString, json.get("epoch").asLong, json.get("operationId").asString,
            json.get("selection").asString, json.get("message").asString, json.get("selector")?.asBoolean ?: false,
        ).also { require(it.epoch > 0 && (epoch == 0L || epoch == it.epoch)) }
    }.getOrNull()
}

// RemoteService serializes the complete operation under State.runLock. A
// missing Go receipt allows one read, never another execution of the intent.
internal class SelectionCommitter {
    private class Entry(val intent: SelectionIntent, val epoch: Long, val before: String, val wasDefault: Boolean = false) {
        var rejection: String? = null
        var committed = false
    }

    private var scope: SettingsFence? = null
    private val latest = mutableMapOf<String, Entry>()

    fun floor(fence: SettingsFence): Long =
        if (scope == fence) latest.values.maxOfOrNull { it.intent.seq } ?: 0L else 0L

    suspend fun submit(
        fence: SettingsFence,
        image: RuntimeImage,
        intent: SelectionIntent,
        query: Boolean,
        owned: () -> Boolean,
        core: suspend (SelectionIntent, Long, Boolean) -> SelectionObservation?,
        persist: (RuntimeImage) -> Boolean,
    ): SettingsReceipt? {
        if (!owned()) return null
        if (scope != fence) {
            latest.clear()
            scope = fence
        }
        fun rejected(reason: String) = SettingsReceipt(fence, reason, "rejected", operationId = intent.id)
        val preceding = latest[intent.group]
        val entry: Entry
        var result: SelectionObservation? = null
        if (query || preceding?.intent == intent) {
            entry = preceding?.takeIf { it.intent == intent } ?: return null
            if (entry.epoch == 0L) return null // Preflight never authorized a mutation.
            entry.rejection?.let { return rejected(it) }
        } else {
            if (preceding != null && preceding.intent.seq >= intent.seq) return null
            // Even a lost preflight response supersedes an older queued tap.
            latest[intent.group] = Entry(intent, 0L, "")
            val before = core(intent, 0, false) ?: return null
            if (!owned()) return null
            // An effective node may have come from default-selected. Rollback
            // must not pin that node if there was no manual override.
            val wasDefault = before.selector && runCatching {
                JsonParser.parseString(image.setup).asJsonObject.getAsJsonObject("selected-map")
                    ?.get(intent.group)?.asString.isNullOrEmpty()
            }.getOrDefault(false)
            entry = Entry(intent, before.epoch, if (wasDefault) "" else before.selection, wasDefault)
            latest[intent.group] = entry
            if (before.stage == "rejected") {
                entry.rejection = before.message
                return rejected(before.message)
            }
            if (before.stage != "observed") return null
            if (runCatching { image.selected(intent) }.isFailure) {
                entry.rejection = "Selection sequence expired"
                return rejected(requireNotNull(entry.rejection))
            }
            result = core(intent, entry.epoch, true)
            if (!owned()) return null
            if (result?.stage == "rejected") {
                entry.rejection = result.message
                return rejected(result.message)
            }
        }
        if (result == null || result.stage != "selected") {
            result = core(intent, entry.epoch, false)?.takeIf { it.stage == "observed" } ?: return null
        }
        if (!owned() || result.operationId != intent.id || result.selection != intent.choice) return null
        if (!entry.committed) {
            val next = image.selected(intent)
            if (!persist(next)) {
                // A failed disk write cannot confirm the new choice. Only
                // report rejection if Go also verified the previous value.
                if (!owned()) return null
                if (entry.before != intent.choice) {
                    val undo = intent.copy(
                        id = UUID.randomUUID().toString().replace("-", ""),
                        choice = entry.before, restoreDefault = entry.wasDefault,
                    )
                    val restored = core(undo, entry.epoch, true) ?: return null
                    if (restored.stage != "selected" || restored.operationId != undo.id ||
                        restored.selection != entry.before || !owned()
                    ) return null
                }
                entry.rejection = "Selection could not be saved"
                return rejected(requireNotNull(entry.rejection))
            }
            entry.committed = true
        }
        return SettingsReceipt(fence, "", "selected", operationId = intent.id, selection = result.selection)
    }
}
