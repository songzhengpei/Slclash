package com.follow.clash.plugins

import android.Manifest
import android.app.Activity
import androidx.core.app.ActivityCompat
import com.follow.clash.service.HomeWifi
import io.flutter.plugin.common.MethodChannel.Result

internal class HomeWifiRequest {
    private var pending: Result? = null

    fun read(activity: Activity?, request: Boolean, result: Result) {
        if (activity == null || pending != null) {
            result.success(null)
        } else if (HomeWifi.permitted(activity)) {
            result.success(HomeWifi.read(activity))
        } else if (!request) {
            result.error("wifiPermission", null, null)
        } else {
            pending = result
            runCatching {
                ActivityCompat.requestPermissions(
                    activity,
                    arrayOf(Manifest.permission.ACCESS_COARSE_LOCATION, Manifest.permission.ACCESS_FINE_LOCATION),
                    CODE,
                )
            }.onFailure { finish(null) }
        }
    }

    fun finish(activity: Activity?) {
        val result = pending ?: return
        pending = null
        read(activity, false, result)
    }

    companion object {
        const val CODE = 1004
    }
}
