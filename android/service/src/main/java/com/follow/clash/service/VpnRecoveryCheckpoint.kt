package com.follow.clash.service

import android.content.Context
import android.os.Build
import com.follow.clash.common.AccessControlMode
import com.follow.clash.service.models.AccessControlProps
import com.follow.clash.service.models.SessionState
import com.follow.clash.service.models.VpnOptions
import com.google.gson.JsonArray
import com.google.gson.JsonObject
import com.google.gson.JsonParser
import java.io.File
import java.io.FileOutputStream
import java.util.UUID

internal const val VPN_RECOVERY_SCHEMA_VERSION = 1
internal const val VPN_RECOVERY_MAX_FAILURES = 3

internal data class QuickSetupPayload(
    val initParamsJson: String,
    val setupParamsJson: String,
    val runtimeVersion: String? = null,
)

internal data class VpnRecoveryCheckpoint(
    val schemaVersion: Int = VPN_RECOVERY_SCHEMA_VERSION,
    val installEpoch: Long,
    val sessionId: Long,
    val startedAt: Long,
    val state: String,
    val setup: QuickSetupPayload,
    val options: VpnOptions,
    val recoveryFailures: Int = 0,
    val updatedAt: Long,
    val applicationPauseActive: Boolean = false,
    val applicationRetentionStartedAt: Long = 0L,
    val manualResume: ManualResumeStamp? = null,
) {
    fun withState(nextState: String, now: Long) = copy(
        state = nextState,
        recoveryFailures = 0,
        updatedAt = now,
        applicationPauseActive = nextState == SessionState.PAUSED && applicationPauseActive,
        manualResume = manualResume.takeIf { nextState == SessionState.RUNNING },
    )

    fun withFailureCount(count: Int, now: Long) = copy(
        recoveryFailures = count,
        updatedAt = now,
    )
}

internal fun shouldKeepVpnServiceSticky(
    forceNonSticky: Boolean,
    checkpointValid: Boolean,
): Boolean = !forceNonSticky && checkpointValid

internal fun shouldStartStickyRecovery(
    recoveryRequested: Boolean,
    checkpointValid: Boolean,
    recoveryAlreadyActive: Boolean,
): Boolean = recoveryRequested && checkpointValid && !recoveryAlreadyActive

internal fun isCheckpointCompatible(
    checkpoint: VpnRecoveryCheckpoint,
    installEpoch: Long,
): Boolean = installEpoch > 0L && checkpoint.installEpoch == installEpoch &&
    checkpoint.recoveryFailures < VPN_RECOVERY_MAX_FAILURES

internal fun quickSetupPayloadFromSharedState(
    rawSharedState: String,
    homeDir: String,
    sdkInt: Int,
): QuickSetupPayload? = runCatching {
    val sharedState = JsonParser.parseString(rawSharedState).asJsonObject
    val setupParams = sharedState.get("setupParams")
        ?.takeUnless { it.isJsonNull }
        ?.asJsonObject
        ?: return null
    val initParams = JsonObject().apply {
        addProperty("home-dir", homeDir)
        addProperty("version", sdkInt)
    }
    QuickSetupPayload(
        initParamsJson = initParams.toString(),
        setupParamsJson = setupParams.toString(),
    )
}.getOrNull()

internal fun loadPersistedQuickSetupPayload(context: Context): QuickSetupPayload? {
    val raw = context.getSharedPreferences(
        "FlutterSharedPreferences",
        Context.MODE_PRIVATE,
    ).getString("flutter.sharedState", null) ?: return null
    return quickSetupPayloadFromSharedState(
        rawSharedState = raw,
        homeDir = context.filesDir.path,
        sdkInt = Build.VERSION.SDK_INT,
    )
}

internal object VpnRecoveryCheckpointCodec {
    fun encode(checkpoint: VpnRecoveryCheckpoint): String = JsonObject().apply {
        addProperty("schemaVersion", checkpoint.schemaVersion)
        addProperty("installEpoch", checkpoint.installEpoch)
        addProperty("sessionId", checkpoint.sessionId)
        addProperty("startedAt", checkpoint.startedAt)
        addProperty("state", checkpoint.state)
        addProperty("initParamsJson", checkpoint.setup.initParamsJson)
        addProperty("setupParamsJson", checkpoint.setup.setupParamsJson)
        checkpoint.setup.runtimeVersion?.let { addProperty("runtimeVersion", it) }
        addProperty("recoveryFailures", checkpoint.recoveryFailures)
        addProperty("updatedAt", checkpoint.updatedAt)
        addProperty("applicationPauseActive", checkpoint.applicationPauseActive)
        addProperty("applicationRetentionStartedAt", checkpoint.applicationRetentionStartedAt)
        checkpoint.manualResume?.takeIf { checkpoint.state == SessionState.RUNNING }?.let {
            add("manualResume", it.encode())
        }
        add("options", encodeOptions(checkpoint.options))
    }.toString()

    fun decode(raw: String): VpnRecoveryCheckpoint? = runCatching {
        val root = JsonParser.parseString(raw).asJsonObject
        val options = decodeOptions(root.getAsJsonObject("options"))
        VpnRecoveryCheckpoint(
            schemaVersion = root.requiredInt("schemaVersion"),
            installEpoch = root.requiredLong("installEpoch"),
            sessionId = root.requiredLong("sessionId"),
            startedAt = root.requiredLong("startedAt"),
            state = root.requiredString("state"),
            setup = QuickSetupPayload(
                initParamsJson = root.requiredString("initParamsJson"),
                setupParamsJson = root.requiredString("setupParamsJson"),
                runtimeVersion = root.get("runtimeVersion")?.asString,
            ),
            options = options,
            recoveryFailures = root.requiredInt("recoveryFailures"),
            updatedAt = root.requiredLong("updatedAt"),
            applicationPauseActive = root.get("applicationPauseActive")?.asBoolean ?: false,
            applicationRetentionStartedAt = root.get("applicationRetentionStartedAt")?.asLong ?: 0L,
            manualResume = ManualResumeStamp.decode(root),
        )
    }.getOrNull()?.takeIf(::isStructurallyValid)

    private fun isStructurallyValid(checkpoint: VpnRecoveryCheckpoint): Boolean =
        checkpoint.schemaVersion == VPN_RECOVERY_SCHEMA_VERSION &&
            checkpoint.sessionId > 0L &&
            checkpoint.startedAt > 0L &&
            checkpoint.state in setOf(SessionState.RUNNING, SessionState.PAUSED) &&
            checkpoint.setup.initParamsJson.isNotBlank() &&
            checkpoint.setup.setupParamsJson.isNotBlank() &&
            checkpoint.options.enable &&
            checkpoint.recoveryFailures in 0..VPN_RECOVERY_MAX_FAILURES

    private fun encodeOptions(options: VpnOptions) = JsonObject().apply {
        addProperty("enable", options.enable)
        addProperty("port", options.port)
        addProperty("ipv6", options.ipv6)
        addProperty("dnsHijacking", options.dnsHijacking)
        addProperty("allowBypass", options.allowBypass)
        addProperty("systemProxy", options.systemProxy)
        addProperty("stack", options.stack)
        add("bypassDomain", options.bypassDomain.toJsonArray())
        add("routeAddress", options.routeAddress.toJsonArray())
        add("accessControl", JsonObject().apply {
            addProperty("enable", options.accessControlProps.enable)
            addProperty(
                "mode",
                when (options.accessControlProps.mode) {
                    AccessControlMode.ACCEPT_SELECTED -> "acceptSelected"
                    AccessControlMode.REJECT_SELECTED -> "rejectSelected"
                },
            )
            add("acceptList", options.accessControlProps.acceptList.toJsonArray())
            add("rejectList", options.accessControlProps.rejectList.toJsonArray())
        })
    }

    private fun decodeOptions(root: JsonObject): VpnOptions {
        val access = root.getAsJsonObject("accessControl")
        val mode = when (access.requiredString("mode")) {
            "acceptSelected" -> AccessControlMode.ACCEPT_SELECTED
            "rejectSelected" -> AccessControlMode.REJECT_SELECTED
            else -> error("Unknown access-control mode")
        }
        return VpnOptions(
            enable = root.requiredBoolean("enable"),
            port = root.requiredInt("port"),
            ipv6 = root.requiredBoolean("ipv6"),
            dnsHijacking = root.requiredBoolean("dnsHijacking"),
            accessControlProps = AccessControlProps(
                enable = access.requiredBoolean("enable"),
                mode = mode,
                acceptList = access.requiredStringList("acceptList"),
                rejectList = access.requiredStringList("rejectList"),
            ),
            allowBypass = root.requiredBoolean("allowBypass"),
            systemProxy = root.requiredBoolean("systemProxy"),
            bypassDomain = root.requiredStringList("bypassDomain"),
            stack = root.requiredString("stack"),
            routeAddress = root.requiredStringList("routeAddress"),
        )
    }

    private fun List<String>.toJsonArray() = JsonArray().also { array ->
        forEach(array::add)
    }

    private fun JsonObject.requiredString(name: String): String = get(name).asString
    private fun JsonObject.requiredBoolean(name: String): Boolean = get(name).asBoolean
    private fun JsonObject.requiredInt(name: String): Int = get(name).asInt
    private fun JsonObject.requiredLong(name: String): Long = get(name).asLong
    private fun JsonObject.requiredStringList(name: String): List<String> =
        getAsJsonArray(name).map { it.asString }
}

internal interface RecoveryStorage {
    val installEpoch: Long
    val checkpoint: String?
    val grantId: String?
    fun commit(raw: String?, grantId: String): Boolean
    fun readGrant(): String?
    fun writeGrant(value: String, current: () -> Boolean)
    fun revokeGrant()
}

// Only the final file authorizes recovery. A failed sync or close must
// leave even a fully written new grant invisible across process restarts.
internal fun publishRecoveryGrant(
    destination: File,
    value: String,
    current: () -> Boolean,
    replace: (File, File) -> Unit = { from, to -> check(from.renameTo(to)) },
    sync: (FileOutputStream) -> Unit = { it.fd.sync() },
) {
    val staged = File(destination.parentFile, destination.name + ".pending")
    try {
        staged.outputStream().use {
            it.write(value.toByteArray())
            sync(it)
        }
        check(current())
        replace(staged, destination)
    } finally {
        runCatching { staged.delete() }
    }
}

private class AndroidRecoveryStorage(context: Context) : RecoveryStorage {
    private val appContext = context.applicationContext
    private val preferences by lazy {
        appContext.getSharedPreferences("vpn_recovery_checkpoint", Context.MODE_PRIVATE)
    }
    private val grantFile get() = File(appContext.noBackupFilesDir, "vpn_recovery_grant")

    override val installEpoch: Long
        get() = runCatching {
            appContext.packageManager.getPackageInfo(appContext.packageName, 0).lastUpdateTime
        }.getOrDefault(0L)

    override val checkpoint get() = preferences.getString("checkpoint", null)
    override val grantId get() = preferences.getString("grant_id", null)

    override fun commit(raw: String?, grantId: String): Boolean = preferences.edit()
        .putString("checkpoint", raw)
        .putString("grant_id", grantId)
        .commit()

    override fun readGrant() = grantFile.takeIf { it.length() in 1L..128L }?.readText()

    override fun writeGrant(value: String, current: () -> Boolean) {
        publishRecoveryGrant(grantFile, value, current)
    }

    override fun revokeGrant() {
        grantFile.delete()
    }
}

internal enum class WatchdogAction { ARM, CANCEL, RETRY }

internal class VpnRecoveryStore(
    private val storage: RecoveryStorage,
    private val gate: RecoveryAccess,
) {
    constructor(context: Context) : this(AndroidRecoveryStorage(context), access)

    val installEpoch get() = storage.installEpoch

    private fun VpnRecoveryCheckpoint.grant(id: String) =
        "$installEpoch:$sessionId:$startedAt:$id"

    fun peekValid() = read(cleanInvalid = false)
    fun readValid() = read(cleanInvalid = true)

    // Only the admitted stop may inspect storage while reads are fenced.
    fun definitelyEmpty(owner: RecoveryAccess.Generation): Boolean {
        return gate.withStorage(owner, false) {
            runCatching {
                storage.checkpoint == null && storage.readGrant() == null && owner === gate.current
            }.getOrDefault(false)
        }
    }

    private fun read(cleanInvalid: Boolean): VpnRecoveryCheckpoint? {
        val owner = gate.current
        if (!owner.readable) return null
        return gate.withStorage(owner, null) { readLocked(owner, cleanInvalid) }
    }

    // A busy store is neither authorization to re-arm nor evidence of a
    // missing grant. Leave the alarm alone until the next heartbeat.
    fun watchdogAction(): WatchdogAction {
        val owner = gate.current
        if (!owner.readable) return WatchdogAction.CANCEL
        return gate.withStorage(owner, WatchdogAction.RETRY) {
            if (readLocked(owner, cleanInvalid = true) == null) WatchdogAction.CANCEL
            else WatchdogAction.ARM
        }
    }

    private fun readLocked(
        owner: RecoveryAccess.Generation,
        cleanInvalid: Boolean,
    ): VpnRecoveryCheckpoint? {
        return runCatching {
            val raw = storage.checkpoint ?: return null
            val checkpoint = VpnRecoveryCheckpointCodec.decode(raw)
            val epoch = installEpoch
            if (epoch <= 0L) return null
            if (checkpoint == null || !isCheckpointCompatible(checkpoint, epoch)) {
                if (cleanInvalid) clear()
                return null
            }
            val id = storage.grantId ?: return null
            if (storage.readGrant() != checkpoint.grant(id) || owner !== gate.current) return null
            checkpoint
        }.getOrNull()
    }

    fun save(checkpoint: VpnRecoveryCheckpoint, authorize: Boolean = false): Boolean {
        val owner = gate.current
        if (owner.blocked || checkpoint.installEpoch <= 0L) return false
        return gate.withStorage(owner, false) {
            runCatching {
                val previousId = storage.grantId
                val previous = storage.checkpoint
                val id = if (authorize) {
                    UUID.randomUUID().toString()
                } else {
                    if (!owner.readable) return false
                    val current = previousId ?: return false
                    if (storage.readGrant() != checkpoint.grant(current)) return false
                    current
                }
                val raw = VpnRecoveryCheckpointCodec.encode(checkpoint)
                if (!runCatching { storage.commit(raw, id) }.getOrDefault(false)) {
                    // SharedPreferences can change its in-process cache even
                    // when commit returns false. The old grant can still match
                    // this session, so restore its original pair under the gate.
                    if (owner === gate.current && previousId != null && storage.checkpoint == raw &&
                        storage.grantId == id
                    ) storage.commit(previous, previousId)
                    return false
                }
                if (owner !== gate.current) return false
                if (authorize) storage.writeGrant(checkpoint.grant(id)) { owner === gate.current }
                owner.readable = true
                owner === gate.current
            }.getOrDefault(false)
        }
    }

    fun clear(): Boolean = gate.withStorage(gate.current, false) {
        // Independent of the preferences commit. A surviving checkpoint alone
        // is insufficient to authorize a restart after a failed removal.
        runCatching { storage.revokeGrant() }
        // A failed SharedPreferences commit can still remove the in-memory key.
        // Always change another key to force a real disk write on every retry.
        runCatching { storage.commit(null, UUID.randomUUID().toString()) }.getOrDefault(false)
    }

    companion object {
        val access = RecoveryAccess()
    }
}
