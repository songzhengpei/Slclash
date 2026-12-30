package com.follow.clash.common

import androidx.annotation.Keep
import com.google.gson.annotations.SerializedName

@Keep
enum class QuickAction {
    STOP,
    START,
    TOGGLE,
    SMART_STOP,
    SMART_RESUME,
}

@Keep
enum class AccessControlMode {
    @SerializedName("acceptSelected")
    ACCEPT_SELECTED,

    @SerializedName("rejectSelected")
    REJECT_SELECTED,
}