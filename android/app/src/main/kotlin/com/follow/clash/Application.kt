package com.follow.clash

import android.app.Application
import android.content.Context
import android.os.Build
import androidx.annotation.Keep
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
            ProviderPullDiagnostics.enabled = BuildConfig.BETA_DIAGNOSTICS && remote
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

// Loaded lazily by the existing JNI library. No Core initialization here.
@Keep
object ProviderPullDiagnostics {
    @Volatile var enabled = false

    @JvmStatic
    fun available(): Boolean = enabled

    @JvmStatic
    fun pull(generation: Long, outcome: Int): Long {
        if (!enabled) return 0L
        if (outcome == -1 && generation == 0L) return BetaDiagnostics.captureGeneration()
        if (generation != 0L && (outcome == 0 || outcome == 1)) {
            BetaDiagnostics.recordNative(
                generation, if (outcome == 1) "providerAutoSuccess" else "providerAutoFailed",
            )
        }
        return 0L
    }
}
