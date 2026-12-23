package com.follow.clash.service

import com.follow.clash.service.modules.NotificationModule
import kotlin.test.Test
import kotlin.test.assertEquals

class NotificationAccentTest {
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
