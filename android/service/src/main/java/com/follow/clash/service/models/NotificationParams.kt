package com.follow.clash.service.models

import com.follow.clash.common.ServiceLabels
import android.os.Parcelable
import kotlinx.parcelize.Parcelize

@Parcelize
data class NotificationParams(
    val title: String = ServiceLabels.brand,
    val stopText: String = ServiceLabels.stop,
    val onlyStatisticsProxy: Boolean = false,
) : Parcelable