package com.follow.clash.models

import com.follow.clash.common.ServiceLabels
import com.follow.clash.service.models.VpnOptions
import com.google.gson.annotations.SerializedName

data class SharedState(
    val startTip: String = ServiceLabels.startingVpn,
    val stopTip: String = ServiceLabels.stoppingVpn,
    val currentProfileName: String = ServiceLabels.brand,
    val stopText: String = ServiceLabels.stop,
    val onlyStatisticsProxy: Boolean = false,
    val vpnOptions: VpnOptions? = null,
    val setupParams: SetupParams? = null,
)

data class SetupParams(
    @SerializedName("test-url")
    val testUrl: String,
    @SerializedName("selected-map")
    val selectedMap: Map<String, String>,
)
