package com.follow.clash.service.models

import android.os.Parcelable
import kotlinx.parcelize.Parcelize

object SessionState {
    const val STOPPED = "STOPPED"
    const val STARTING = "STARTING"
    const val RUNNING = "RUNNING"
    const val PAUSED = "PAUSED"
    const val STOPPING = "STOPPING"

    fun keepsRemoteService(state: String): Boolean {
        return state != STOPPED
    }
}

@Parcelize
data class SessionSnapshot(
    val sessionId: Long = 0L,
    val state: String = SessionState.STOPPED,
    val startedAt: Long = 0L,
    val smartPaused: Boolean = false,
    val lastErrorCode: String? = null,
    val lastErrorMessage: String? = null,
) : Parcelable {
    companion object {
        fun stopped(
            errorCode: String? = null,
            errorMessage: String? = null,
        ) = SessionSnapshot(
            lastErrorCode = errorCode,
            lastErrorMessage = errorMessage,
        )
    }
}

// PendingIntent identity includes Intent.data, but ignores extras. Keep both
// values stable across pause/resume and sticky recovery of the same session.
fun SessionSnapshot.notificationStopData(): String? =
    if (sessionId > 0L && state != SessionState.STOPPED) {
        "slclash-stop://session/$sessionId/$startedAt"
    } else null

fun SessionSnapshot.canResumeSession(id: Long, start: Long): Boolean =
    id > 0L && sessionId == id && startedAt == start &&
        (state == SessionState.PAUSED || state == SessionState.RUNNING)

object SessionTransitions {
    fun starting(sessionId: Long, startedAt: Long) = SessionSnapshot(
        sessionId = sessionId,
        state = SessionState.STARTING,
        startedAt = startedAt,
    )

    fun running(snapshot: SessionSnapshot) = snapshot.copy(
        state = SessionState.RUNNING,
        smartPaused = false,
    )

    fun paused(snapshot: SessionSnapshot) = snapshot.copy(
        state = SessionState.PAUSED,
        smartPaused = true,
    )

    fun stopping(snapshot: SessionSnapshot) = snapshot.copy(state = SessionState.STOPPING)
}
