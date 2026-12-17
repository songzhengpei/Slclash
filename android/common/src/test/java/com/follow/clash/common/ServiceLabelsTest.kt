package com.follow.clash.common

import java.util.Locale
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class ServiceLabelsTest {
    @Test
    fun localizedDefaultsPreserveCustomChannelNames() {
        val original = Locale.getDefault()
        try {
            Locale.setDefault(Locale.ENGLISH)
            assertEquals("SlClash service", ServiceLabels.channelName)
            assertEquals("Starting proxy service…", ServiceLabels.startingService)
            assertEquals("Stop", ServiceLabels.stop)
            assertTrue(ServiceLabels.needsChannelRename("SERVICE_CHANNEL"))
            assertFalse(ServiceLabels.needsChannelRename("SlClash service"))
            Locale.setDefault(Locale.SIMPLIFIED_CHINESE)
            assertEquals("SlClash 服务", ServiceLabels.channelName)
            assertEquals("正在启动代理服务…", ServiceLabels.startingService)
            assertEquals("停止", ServiceLabels.stop)
            assertTrue(ServiceLabels.needsChannelRename("SlClash service"))
            assertFalse(ServiceLabels.needsChannelRename("自定义"))
        } finally {
            Locale.setDefault(original)
        }
    }
}
