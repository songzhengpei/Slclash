package com.follow.clash.service

import com.follow.clash.service.modules.NotificationModule
import com.follow.clash.service.modules.NotificationArtwork
import com.follow.clash.common.ServiceLabels
import com.follow.clash.service.models.NotificationParams
import com.follow.clash.service.models.SessionTransitions
import com.follow.clash.service.modules.extended
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals

class NotificationAccentTest {
    @Test
    fun pauseReplacesSpeedImmediatelyAndKeepsStopAndAlias() {
        val image = NotificationArtwork("com.follow.clash.Launcher09b", 123)
        val session = SessionTransitions.running(SessionTransitions.starting(7, 42))
        val params = NotificationParams(title = "SlClash")
        val paused = params.extended(image, SessionTransitions.paused(session)) { error("sampled while paused") }
        val resumed = params.extended(image, session) { "speed" }
        assertEquals(ServiceLabels.smartPaused, paused.contentText)
        assertEquals("speed", resumed.contentText)
        assertEquals(123, paused.artwork.icon)
        assertEquals(resumed.stopData, paused.stopData)
    }


    @Test
    fun sameColorDifferentFinishInvalidatesTheNotificationEvenWithoutResource() {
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
