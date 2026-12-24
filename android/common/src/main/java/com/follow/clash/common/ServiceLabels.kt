package com.follow.clash.common

import java.util.Locale

object ServiceLabels {
    const val brand = "SlClash"
    private val chinese get() = Locale.getDefault().language == "zh"

    val smartPaused get() = if (chinese) "智能暂停中" else "Smart pause active"
    val stop get() = if (chinese) "停止" else "Stop"
    val startingVpn get() = if (chinese) "正在启动 VPN…" else "Starting VPN…"
    val stoppingVpn get() = if (chinese) "正在停止 VPN…" else "Stopping VPN…"
    val startingService get() = if (chinese) "正在启动代理服务…" else "Starting proxy service…"
    val channelName get() = if (chinese) "$brand 服务" else "$brand service"

    fun needsChannelRename(name: String) =
        name != channelName && name in setOf("SERVICE_CHANNEL", "$brand 服务", "$brand service")
}
