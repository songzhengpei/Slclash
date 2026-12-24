package com.follow.clash.service

import com.follow.clash.service.modules.NotificationModule
import com.follow.clash.service.modules.NotificationArtwork
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals

class NotificationAccentTest {
    @Test
    fun sameColorDifferentFinishInvalidatesTheNotificationEvenWithoutBitmap() {
        val gradient = NotificationArtwork("com.follow.clash.Launcher10a", null)
        val glass = NotificationArtwork("com.follow.clash.Launcher10b", null)
        assertEquals(0xfffa682d.toInt(), gradient.accent)
        assertEquals(gradient.accent, glass.accent)
        assertNotEquals(gradient, glass)
        assertEquals(0xff515ae7.toInt(), NotificationArtwork(null, null).accent)
    }

    @Test
    fun notificationUsesOneAccentPerLauncherFamily() {
        val colors = listOf("04", "06", "09", "10").map { family ->
            val variants = ('a'..'c').map { style ->
                NotificationModule.accentForAlias("com.follow.clash.Launcher$family$style")
            }
            variants.distinct().single()
        }
        val original = NotificationModule.accentForAlias("com.follow.clash.MainActivity")
        assertEquals(original, NotificationModule.accentForAlias(null))
        assertEquals(5, (colors + original).distinct().size)
    }
}
