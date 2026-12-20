package com.follow.clash

import com.follow.clash.plugins.ApkIdentity
import com.follow.clash.plugins.PendingInstall
import com.follow.clash.plugins.acceptsUpdate
import com.follow.clash.plugins.claimUpdateApk
import java.io.File
import java.nio.file.Files
import java.security.MessageDigest
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class UpdateApkTest {
    private val host = ApkIdentity("com.slclash.app", "2.2.6", 30, "current")
    private val apk = host.copy(version = "2.10.1", code = 31)

    @Test
    fun requiresSameStablePackageAndCurrentCertificate() {
        assertTrue(acceptsUpdate(host, apk, apk.version))
        for (owner in listOf(host.copy(name = "com.slclash.app.dev"), host.copy(signer = ""))) {
            assertFalse(acceptsUpdate(owner, apk.copy(name = owner.name, signer = owner.signer), apk.version))
        }
        for (bad in listOf(
            apk.copy(name = "another.package"),
            apk.copy(signer = "previous"),
            apk.copy(signer = ""),
            apk.copy(signer = "unrecognized"),
        )) assertFalse(acceptsUpdate(host, bad, apk.version))
    }

    @Test
    fun requiresExactStableVersionAndStrictIncreaseOfNameAndCode() {
        assertFalse(acceptsUpdate(host, apk, "2.11.0"))
        assertFalse(acceptsUpdate(host.copy(version = "2.2.6-beta"), apk, apk.version))
        for (version in listOf("2.2.6", "2.2.5", "1.11.7", "3.0.0-beta", "v3.0.0", "3.2", "3.2.999999999999")) {
            assertFalse(acceptsUpdate(host, apk.copy(version = version), version))
        }
        for (code in listOf(29L, 30L)) {
            assertFalse(acceptsUpdate(host, apk.copy(code = code), apk.version))
        }
    }

    @Test
    fun channelSwitchRequiresExplicitIntentAndAnExactHigherCode() {
        val beta = host.copy(version = "9.9.9", code = 80)
        val target = apk.copy(code = 81)
        assertTrue(acceptsUpdate(host, beta, beta.version, 80, true))
        assertFalse(acceptsUpdate(host, beta, beta.version, 80))
        assertFalse(acceptsUpdate(host, beta, beta.version, 81, true))
        assertTrue(acceptsUpdate(beta, target, target.version, 81, true))
        assertFalse(acceptsUpdate(beta, apk, apk.version, 31, true))
        assertTrue(acceptsUpdate(beta, beta.copy(code = 81), beta.version, 81))
        assertFalse(acceptsUpdate(beta, beta, beta.version, 80))
        assertFalse(acceptsUpdate(host, apk, apk.version, 31, true))
    }

    @Test
    fun betaSentinelIsNeitherAStableHostNorACandidate() {
        val beta = host.copy(version = "9.9.9", code = 80)
        val next = apk.copy(version = "10.0.0", code = 81)
        assertFalse(acceptsUpdate(host, beta, beta.version))
        assertFalse(acceptsUpdate(beta, next, next.version))
        assertTrue(acceptsUpdate(host, next, next.version))
    }

    @Test
    fun detachAndLateJobCompletionCannotDuplicateOrStealAnInstallReply() {
        val pending = PendingInstall()
        val results = mutableListOf<String>()
        val first: (String) -> Unit = { results.add("first=$it") }
        val next: (String) -> Unit = { results.add("next=$it") }
        assertTrue(pending.begin(first))
        assertFalse(pending.begin(next))
        pending.cancel()
        assertTrue(pending.begin(next))
        assertFalse(pending.owns(first))
        pending.complete(first, "unavailable")
        assertTrue(pending.owns(next))
        pending.complete(next, "launched")
        pending.complete(next, "unavailable")
        pending.cancel()
        assertEquals(listOf("first=unavailable", "next=launched"), results)
    }

    private fun withCache(block: (File) -> Unit) {
        val cache = Files.createTempDirectory("slclash-update").toFile()
        try {
            File(cache, "updates").mkdir()
            block(cache)
        } finally {
            cache.deleteRecursively()
        }
    }

    private val libraries = listOf("libclash.so", "libflutter.so", "libcore.so", "libapp.so")
    private fun archive(
        cache: File,
        names: List<String> = libraries,
        extra: String? = null,
        wrongCpu: Boolean = false,
    ): File {
        val download = File(cache, "updates/test.apk")
        val paths = names.map { "lib/arm64-v8a/$it" }
        // ZipOutputStream refuses duplicate names. Write an equal-length alias
        // and rename it in both the local header and the central directory.
        val alias = extra?.takeIf { it in paths }?.dropLast(1)?.plus("X")
        ZipOutputStream(download.outputStream()).use { zip ->
            for (path in paths + listOfNotNull(alias ?: extra)) {
                zip.putNextEntry(ZipEntry(path))
                val machine = if (wrongCpu && path.endsWith("libapp.so")) 0x3e else 0xb7
                zip.write(
                    byteArrayOf(0x7f, 69, 76, 70, 2, 1) + ByteArray(10) +
                        byteArrayOf(3, 0, machine.toByte(), 0),
                )
                zip.closeEntry()
            }
        }
        if (alias != null) {
            val bytes = download.readText(Charsets.ISO_8859_1)
            download.writeText(bytes.replace(alias, requireNotNull(extra)), Charsets.ISO_8859_1)
        }
        return download
    }

    @Test
    fun acceptsSamePackagesAsReleaseGate() = withCache { cache ->
        val cases = File("../../scripts/testdata/update_apk_cases.tsv").readLines()
            .filterNot { it.isBlank() || it.startsWith("#") }
        assertTrue(cases.isNotEmpty())
        for (row in cases) {
            val (accepted, version, omit, extra, wrongCpu) = row.split('\t')
            val file = archive(cache, libraries - omit, extra.takeUnless { it == "-" }, wrongCpu == "yes")
            val result = claimUpdateApk(cache, file.path, hash(file), version) { _, expected ->
                acceptsUpdate(host, apk.copy(version = version), expected)
            }
            assertEquals(accepted == "yes", result != null, row)
        }
    }

    private fun hash(file: File) = MessageDigest.getInstance("SHA-256")
        .digest(file.readBytes()).joinToString("") { "%02x".format(it) }

    @Test
    fun verifiesTheFilePassedToTheInstallerAndPreventsReclaim() = withCache { cache ->
        val file = archive(cache)
        val digest = hash(file)
        var inspected: File? = null
        val accepted = claimUpdateApk(cache, file.path, digest, apk.version) { claimed, expected ->
            inspected = claimed
            acceptsUpdate(host, apk, expected)
        }
        assertNotNull(accepted)
        assertEquals(inspected, accepted)
        assertFalse(file.exists())
        assertEquals(digest, hash(accepted))
        for (path in listOf(file.path, accepted.path)) {
            assertNull(claimUpdateApk(cache, path, digest, apk.version) { _, _ -> error("reused") })
        }
        assertTrue(accepted.exists())
    }

    @Test
    fun wrongDigestMissingLibrariesMixedAbiAndWrongElfNeverReachPackageCheck() = withCache { cache ->
        fun reject(file: File, expected: String = hash(file)) {
            assertNull(claimUpdateApk(cache, file.path, expected, apk.version) { _, _ -> error("unexpected") })
            assertTrue(File(cache, "updates").listFiles()!!.isEmpty())
        }
        reject(archive(cache), "0".repeat(64))
        for (library in libraries) reject(archive(cache, libraries - library))
        reject(archive(cache, extra = "lib/x86/libother.so"))
        reject(archive(cache, extra = "lib/arm64-v8a/path/libother.so"))
        reject(archive(cache, wrongCpu = true))
    }

    @Test
    fun failedPackageInspectionLeavesNoClaimedFile() = withCache { cache ->
        val file = archive(cache)
        assertNull(claimUpdateApk(cache, file.path, hash(file), apk.version) { _, _ -> false })
        assertTrue(File(cache, "updates").listFiles()!!.isEmpty())
        archive(cache)
        assertFailsWith<IllegalStateException> {
            claimUpdateApk(cache, file.path, hash(file), apk.version) { _, _ -> error("package unavailable") }
        }
        assertTrue(File(cache, "updates").listFiles()!!.isEmpty())
    }

    @Test
    fun incompleteOrOutsideRequestsCannotClaimAnyFile() = withCache { cache ->
        val file = archive(cache)
        val outside = file.copyTo(File(cache, "other.apk"))
        val digest = hash(file)
        val reject = { _: File, _: String -> error("unexpected call") }
        assertNull(claimUpdateApk(cache, file.path, null, null, reject))
        assertNull(claimUpdateApk(cache, file.path, "sha256:$digest", apk.version, reject))
        assertNull(claimUpdateApk(cache, file.path, digest, null, reject))
        assertNull(claimUpdateApk(cache, outside.path, digest, apk.version, reject))
        assertNull(claimUpdateApk(cache, File(cache, "updates/../other.apk").path, digest, apk.version, reject))
        assertTrue(file.exists())
        assertTrue(outside.exists())
    }
}
