package com.follow.clash

import android.app.Application
import android.content.Context
import androidx.annotation.Keep
import com.follow.clash.common.BetaDiagnostics
import com.follow.clash.common.GlobalState
import com.follow.clash.service.VpnController
import com.slclash.app.BuildConfig

class Application : Application() {

    override fun attachBaseContext(base: Context?) {
        super.attachBaseContext(base)
        GlobalState.init(this)
    }

    override fun onCreate() {
        super.onCreate()
        VpnController.ensureInitialized(this)
        VpnController.stickyRestartHandler = { SessionCommandHandler.handleStickyRestart() }
        runCatching {
            ProviderPullDiagnostics.enabled = BuildConfig.BETA_DIAGNOSTICS
            BetaDiagnostics.init(
                this,
                BuildConfig.BETA_DIAGNOSTICS,
                BuildConfig.VERSION_NAME,
                BuildConfig.VERSION_CODE,
                remote = false,
            )
        }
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
                generation,
                if (outcome == 1) "providerAutoSuccess" else "providerAutoFailed",
            )
        }
        return 0L
    }
}
