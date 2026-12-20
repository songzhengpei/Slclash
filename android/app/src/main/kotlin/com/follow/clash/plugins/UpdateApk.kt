package com.follow.clash.plugins

import android.content.pm.ApplicationInfo
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.os.Build
import java.io.DataInputStream
import java.io.File
import java.security.MessageDigest
import java.util.UUID
import java.util.concurrent.atomic.AtomicReference
import java.util.zip.ZipFile

private const val RELEASE_PACKAGE = "com.slclash.app"
private const val BETA_VERSION = "9.9.9"
private val releaseVersion = Regex("""[0-9]+\.[0-9]+\.[0-9]+""")
private val requiredLibraries = setOf("libclash.so", "libcore.so", "libflutter.so", "libapp.so")

internal data class ApkIdentity(
    val name: String,
    val version: String,
    val code: Long,
    val signer: String,
)

// The release manifest must bind both sides of a channel switch. Only
// legacy stable-to-stable updates may lack a published version code.
internal fun acceptsUpdate(
    host: ApkIdentity, apk: ApkIdentity, expected: String,
    expectedCode: Long? = null, crossChannel: Boolean = false,
): Boolean {
    if (host.name != RELEASE_PACKAGE || apk.name != host.name ||
        host.signer.isEmpty() || apk.signer != host.signer ||
        (expectedCode != null && apk.code != expectedCode) ||
        apk.version != expected || host.code <= 0 || apk.code <= host.code ||
        !releaseVersion.matches(host.version) || !releaseVersion.matches(expected)
    ) return false
    val betaHost = host.version == BETA_VERSION
    val betaTarget = apk.version == BETA_VERSION
    if (crossChannel != (betaHost != betaTarget)) return false
    if (betaHost || betaTarget) return expectedCode != null
    val old = host.version.split('.')
    val next = expected.split('.')
    var comparison = 0
    for (i in old.indices) {
        val from = old[i].toIntOrNull() ?: return false
        val to = next[i].toIntOrNull() ?: return false
        if (comparison == 0) comparison = to.compareTo(from)
    }
    return comparison > 0
}

@Suppress("DEPRECATION")
private fun PackageInfo.releaseIdentity(): ApkIdentity? {
    val flags = applicationInfo?.flags ?: return null
    if (flags and (ApplicationInfo.FLAG_DEBUGGABLE or ApplicationInfo.FLAG_TEST_ONLY) != 0) return null
    val certificates = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
        signingInfo?.apkContentsSigners
    } else {
        signatures
    }
    val signer = certificates?.singleOrNull()?.toCharsString() ?: return null
    val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) longVersionCode else versionCode.toLong()
    return ApkIdentity(packageName, versionName ?: return null, code, signer)
}

@Suppress("DEPRECATION")
internal fun PackageManager.acceptsRelease(file: File, expected: String, code: Long?, crossChannel: Boolean): Boolean {
    val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
        PackageManager.GET_SIGNING_CERTIFICATES
    } else {
        PackageManager.GET_SIGNATURES
    }
    val host = getPackageInfo(RELEASE_PACKAGE, flags).releaseIdentity() ?: return false
    val apk = getPackageArchiveInfo(file.path, flags)?.releaseIdentity() ?: return false
    return acceptsUpdate(host, apk, expected, code, crossChannel)
}

private fun File.matchesDigest(expected: String): Boolean {
    val digest = MessageDigest.getInstance("SHA-256")
    inputStream().buffered().use { input ->
        val buffer = ByteArray(64 * 1024)
        while (true) {
            val n = input.read(buffer)
            if (n < 0) break
            digest.update(buffer, 0, n)
        }
    }
    return digest.digest().joinToString("") { "%02x".format(it) }.equals(expected, ignoreCase = true)
}

// Mirror the release checks on the APK itself, including mislabeled ELF binaries.
private fun File.hasArm64Libraries(): Boolean = ZipFile(this).use { zip ->
    val found = mutableSetOf<String>()
    val entries = zip.entries()
    while (entries.hasMoreElements()) {
        val entry = entries.nextElement()
        if (!entry.name.startsWith("lib/") || entry.isDirectory) continue
        val parts = entry.name.split('/')
        if (parts.size != 3 || parts[1] != "arm64-v8a" || !parts[2].endsWith(".so") ||
            !found.add(parts[2])
        ) return false
        zip.getInputStream(entry).use { input ->
            val header = DataInputStream(input)
            // ELF64, little endian, ET_DYN, EM_AARCH64.
            if (header.readInt() != 0x7f454c46 || header.readUnsignedShort() != 0x0201) return false
            header.readFully(ByteArray(10))
            if (header.readInt() != 0x0300b700) return false
        }
    }
    found.containsAll(requiredLibraries)
}

// Claim exactly one private download under a new, never-reused FileProvider URI.
// An invalid call must never cause us to move or delete unrelated files.
internal fun claimUpdateApk(
    cacheDir: File,
    path: String?,
    sha256: String?,
    versionName: String?,
    verifyPackage: (File, String) -> Boolean,
): File? {
    if (path.isNullOrBlank() || sha256 == null || !Regex("[a-fA-F0-9]{64}").matches(sha256) ||
        versionName == null || !releaseVersion.matches(versionName)
    ) return null
    val input = File(path)
    val dir = File(cacheDir, "updates")
    if (input.parentFile != dir || !input.name.endsWith(".apk") ||
        input.name.startsWith("verified-") || !input.isFile ||
        input.canonicalFile != File(cacheDir.canonicalFile, "updates/" + input.name)
    ) return null
    val claimed = File(dir, "verified-" + UUID.randomUUID() + ".apk")
    if (!input.renameTo(claimed)) return null
    var accepted = false
    try {
        accepted = claimed.matchesDigest(sha256) && claimed.hasArm64Libraries() &&
            verifyPackage(claimed, versionName)
        return if (accepted) claimed else null
    } finally {
        if (!accepted) claimed.delete()
    }
}

// Engine detach can race a blocking archive read or a cancelled coroutine.
// A late result only owns its original call, even if the plugin has reattached.
internal class PendingInstall {
    private val current = AtomicReference<((String) -> Unit)?>(null)

    fun begin(reply: (String) -> Unit): Boolean = current.compareAndSet(null, reply)

    fun owns(reply: (String) -> Unit): Boolean = current.get() === reply

    fun complete(reply: (String) -> Unit, outcome: String) {
        if (current.compareAndSet(reply, null)) reply(outcome)
    }

    fun cancel() {
        current.getAndSet(null)?.invoke("unavailable")
    }
}
