package com.follow.clash.service

import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import com.follow.clash.service.models.SessionState
import java.io.File

// A missing record is the only permission to start. In particular neither a
// dangling symlink nor a storage error is evidence that a swap has completed.
internal fun restorePending(home: File): Boolean = try {
    Os.lstat(File(home, ".restore-pending").path)
    true
} catch (e: ErrnoException) {
    e.errno != OsConstants.ENOENT
} catch (_: Exception) {
    true
}

// During the handoff a fence can only be used for prepareRestore. It expires
// when the directory goes away, even if the service process was recreated.
internal fun SettingsFence.exposedForRestore(pending: Boolean) =
    if (pending) copy(epoch = "$epoch:restore") else this

// Caller owns State.runLock. Existing sessions may continue to use their old
// cache generation. Only a stable session can cross the file switch.
internal fun SettingsGate.prepareRestore(
    request: SettingsRequest,
    current: SettingsFence?,
    marker: File,
    transition: Boolean,
): Boolean {
    if (busy || transition || current == null ||
        current.state !in setOf(SessionState.STOPPED, SessionState.RUNNING, SessionState.PAUSED) ||
        request.operation != "prepareRestore" || request.data != current.configRevision ||
        request.expected != current.exposedForRestore(true) ||
        !marker.isDirectory || marker.canonicalFile != marker
    ) return false
    // Acknowledge only after invalidating stale settings, selection and start
    // receipts. Retain the old overlay for the case where Dart rolls back.
    val ticket = begin()
    check(finish(ticket))
    retainSelectionRuntime(current.configRevision)
    return true
}
