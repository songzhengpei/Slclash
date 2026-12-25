package com.follow.clash

import com.follow.clash.service.models.SessionSnapshot
import com.follow.clash.service.models.SessionState
import com.follow.clash.service.models.canResumeSession
import java.util.Locale
import kotlinx.coroutines.CancellationException

internal enum class ManualResumeResult {
    RESUMED, BUSY, PERMISSION_REQUIRED, SESSION_CHANGED, FAILED;

    fun notice(language: String = Locale.getDefault().language): String? {
        val zh = language == "zh"
        return when (this) {
            RESUMED -> null
            BUSY -> if (zh) "正在处理 VPN 连接请求，请稍候。"
                else "A VPN connection request is in progress. Please wait."
            PERMISSION_REQUIRED -> if (zh) "未获得 VPN 授权，请在 SlClash 中点恢复并允许连接。"
                else "VPN permission required. Tap Resume in SlClash and allow the connection."
            SESSION_CHANGED -> if (zh) "代理会话已变化，请确认当前状态。"
                else "The proxy session changed. Check its current status."
            FAILED -> if (zh) "未能确认 VPN 已恢复，请检查其他 VPN 是否正在运行后重试。"
                else "Could not confirm VPN recovery. Check for another active VPN and retry."
        }
    }
}

// A paused VPN has no TUN. Another package can become the prepared VPN
// without the paused session observing onRevoke. Consent can outlive a stop.
internal suspend fun resumeExistingSession(
    current: () -> Boolean,
    snapshot: suspend () -> SessionSnapshot?,
    prepare: suspend () -> Boolean,
    resume: suspend (SessionSnapshot) -> Boolean,
): ManualResumeResult {
    try {
        val target = snapshot() ?: return ManualResumeResult.FAILED
        fun matches(value: SessionSnapshot?) =
            current() && value?.canResumeSession(target.sessionId, target.startedAt) == true
        if (!matches(target)) return ManualResumeResult.SESSION_CHANGED
        if (target.state == SessionState.PAUSED) {
            val granted = prepare()
            val verified = snapshot() ?: return ManualResumeResult.FAILED
            if (!matches(verified)) return ManualResumeResult.SESSION_CHANGED
            if (!granted) return ManualResumeResult.PERMISSION_REQUIRED
        }
        val accepted = resume(target)
        val after = snapshot()
        if (after == null) return ManualResumeResult.FAILED
        if (!matches(after)) return ManualResumeResult.SESSION_CHANGED
        return if (accepted && after.state == SessionState.RUNNING) ManualResumeResult.RESUMED
            else ManualResumeResult.FAILED
    } catch (e: CancellationException) {
        throw e
    } catch (_: Exception) {
        return ManualResumeResult.FAILED
    }
}
