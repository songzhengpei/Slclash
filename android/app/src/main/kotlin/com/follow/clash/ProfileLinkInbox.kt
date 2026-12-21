package com.follow.clash

/**
 * Activity-local, main-thread handoff. Only the most recent link is retained
 * while Flutter starts. Never persist a link or replay it on resubscription.
 */
internal class ProfileLinkInbox {
    private var send: ((String) -> Unit)? = null
    private var pending: String? = null

    fun accept(view: Boolean, history: Boolean, scheme: String?, authority: String?, data: String?) {
        if (!view || history || data == null || authority != "install-config") return
        if (scheme != "clash" && scheme != "clashmeta" && scheme != "flclash") return
        val listener = send
        if (listener == null) pending = data else listener(data)
    }

    fun attach(listener: (String) -> Unit) {
        send = listener
        val initial = pending
        pending = null
        if (initial != null) listener(initial)
    }

    fun clear() {
        send = null
        pending = null
    }
}
