package com.follow.clash.service

import androidx.annotation.RequiresApi
import com.google.gson.JsonParser
import java.io.File
import java.nio.file.Files
import java.nio.file.LinkOption

// Called at most once per :remote process, under the same lock as the
// restore handoff, before the first config can start background fetchers.
// The importer rotates source ownership with the generation. Do not infer
// that a cache is disposable merely from its age or a numbered directory.
@RequiresApi(26)
internal fun retireProviderCaches(
    home: File,
    versions: File,
    checkpoint: String?,
    limit: Int = 256,
    now: () -> Long = System::nanoTime,
) {
    val started = now()
    var remaining = limit
    fun budget() = remaining > 0 && now() - started < 40_000_000L
    fun absent(file: File) = Files.notExists(file.toPath(), LinkOption.NOFOLLOW_LINKS)
    fun directory(file: File) = file.canonicalFile == file &&
        Files.isDirectory(file.toPath(), LinkOption.NOFOLLOW_LINKS)
    fun regular(file: File) = file.canonicalFile == file &&
        Files.isRegularFile(file.toPath(), LinkOption.NOFOLLOW_LINKS)
    val pending = File(home, ".restore-pending")
    if (!absent(pending) || !absent(File(versions, "publishing.json"))) return
    val pattern = Regex("[0-9a-f]{32}")
    fun nonce(file: File) = if (regular(file) && file.length() == 32L) {
        file.readText().takeIf(pattern::matches)
    } else null
    fun visit(dir: File, action: (File) -> Unit) {
        if (!budget() || !directory(dir)) return
        Files.newDirectoryStream(dir.toPath()).use { stream ->
            val iterator = stream.iterator()
            while (budget() && iterator.hasNext()) {
                remaining--
                action(iterator.next().toFile())
            }
        }
    }
    fun cleanProviderType(dir: File) {
        if (!directory(dir)) return
        visit(dir) { entry ->
            if (pattern.matches(entry.name) && regular(entry)) entry.delete()
        }
        dir.delete() // Only succeeds when empty. Never follow links or recurse.
    }
    visit(File(home, ".provider-generations")) { marker ->
        val id = marker.name.toLongOrNull() ?: return@visit
        if (id < 0 || marker.name != id.toString() || !absent(pending)) return@visit
        val current = nonce(marker) ?: return@visit
        val owner = nonce(File(home, ".runtime-owners/$id")) ?: return@visit
        val index = File(versions, "$id/confirmed.json")
        // Skip unpublished and legacy versions. A previous checkpoint must
        // remain replayable until replaced by the current acknowledged one.
        if (!regular(index) || index.length() !in 1L..65536L) return@visit
        val json = JsonParser.parseString(index.readText()).asJsonObject
        if (json.get("owner")?.asString != owner || json.get("cacheGeneration")?.asString != current) return@visit
        if (checkpoint?.startsWith("$id:") == true && checkpoint != json.get("version")?.asString) return@visit
        visit(File(home, "profiles/providers/$id")) { child ->
            when {
                child.name == "proxies" || child.name == "rules" -> cleanProviderType(child)
                child.name != current && pattern.matches(child.name) && directory(child) -> {
                    cleanProviderType(File(child, "proxies"))
                    cleanProviderType(File(child, "rules"))
                    child.delete()
                }
            }
        }
    }
}
