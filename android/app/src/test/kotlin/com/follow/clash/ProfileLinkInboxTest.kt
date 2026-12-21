package com.follow.clash

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class ProfileLinkInboxTest {
    @Test
    fun coldStartWarmIntentAndNoHistoryReplay() {
        val inbox = ProfileLinkInbox()
        val seen = mutableListOf<String>()
        fun offer(data: String?, scheme: String = "clash", authority: String = "install-config",
                  view: Boolean = true, history: Boolean = false) =
            inbox.accept(view, history, scheme, authority, data)
        offer("first")
        offer("latest", "flclash")
        inbox.attach { seen.add(it) }
        offer("warm", "clashmeta")
        offer("old", history = true)
        offer("other", view = false)
        offer("unsupported", "other")
        offer("wrong", authority = "user@install-config")
        offer(null)
        inbox.clear()
        inbox.attach { seen.add(it) }
        assertEquals(listOf("latest", "warm"), seen)
    }

    @Test
    fun destructionDropsPendingLink() {
        val inbox = ProfileLinkInbox()
        inbox.accept(true, false, "clash", "install-config", "pending")
        inbox.clear()
        val seen = mutableListOf<String>()
        inbox.attach { seen.add(it) }
        assertTrue(seen.isEmpty())
    }
}
