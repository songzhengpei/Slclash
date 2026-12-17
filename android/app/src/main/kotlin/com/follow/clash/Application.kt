package com.follow.clash

import android.app.Application
import android.content.Context
import android.os.Build
import com.follow.clash.common.GlobalState
import com.follow.clash.common.BetaDiagnostics
import com.slclash.app.BuildConfig
import com.follow.clash.common.processName
import com.follow.clash.service.VpnProcessRecovery

class Application : Application() {

    override fun attachBaseContext(base: Context?) {
        super.attachBaseContext(base)
        GlobalState.init(this)
    }

    override fun onCreate() {
        super.onCreate()
        // The UI process can come back in ~1s via SystemUI TileService after a
        // vendor low-memory kill. Only request recovery here; :remote decides
        // whether the checkpoint still allows it.
        val remote = isRemoteProcess()
        runCatching {
            BetaDiagnostics.init(
                this, BuildConfig.BETA_DIAGNOSTICS,
                BuildConfig.VERSION_NAME, BuildConfig.VERSION_CODE, remote,
            )
        }
        if (!remote) {
            VpnProcessRecovery.request(this, "application")
        }
    }

    private fun isRemoteProcess(): Boolean {
        val name = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            getProcessName()
        } else {
            processName
        }
        return name?.endsWith(":remote") == true
    }
}
