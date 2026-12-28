package com.follow.clash

import android.content.Intent
import android.graphics.drawable.ColorDrawable
import android.os.Bundle
import android.util.Log
import com.follow.clash.plugins.AppPlugin
import com.follow.clash.plugins.Phase4PerfPlugin
import com.follow.clash.plugins.ServicePlugin
import com.follow.clash.plugins.TilePlugin
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class HostActivity : FlutterActivity() {
    private var ownedEngine: FlutterEngine? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        window.setBackgroundDrawable(ColorDrawable(LaunchTheme.background(this)))
        super.onCreate(savedInstanceState)
        if (Phase4PerfGate.enabled(this)) {
            handlePhase4Intent(intent)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (Phase4PerfGate.enabled(this)) {
            handlePhase4Intent(intent)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.plugins.add(AppPlugin())
        flutterEngine.plugins.add(ServicePlugin())
        flutterEngine.plugins.add(TilePlugin())
        if (Phase4PerfGate.enabled(this)) {
            flutterEngine.plugins.add(Phase4PerfPlugin())
        }
        ownedEngine = flutterEngine
        SessionCommandHandler.flutterEngine = flutterEngine
    }

    override fun onDestroy() {
        if (SessionCommandHandler.flutterEngine === ownedEngine) {
            SessionCommandHandler.flutterEngine = null
        }
        ownedEngine = null
        super.onDestroy()
    }

    private fun handlePhase4Intent(intent: Intent?) {
        val cmd = intent?.getStringExtra(EXTRA_CMD) ?: return
        if (cmd == "remove_task") {
            Log.i(TAG, "remove_task invoked")
            finishAndRemoveTask()
            return
        }
        val extras = HashMap<String, String>()
        extras["cmd"] = cmd
        intent.extras?.keySet()?.forEach { key ->
            intent.getStringExtra(key)?.let { extras[key] = it }
        }
        val plugin = SessionCommandHandler.flutterEngine?.plugin<Phase4PerfPlugin>()
        if (plugin == null) {
            Log.w(TAG, "drop cmd=$cmd engine=${SessionCommandHandler.flutterEngine != null}")
            return
        }
        plugin.dispatch(cmd, extras)
    }

    companion object {
        private const val TAG = "Phase4Perf"
        const val EXTRA_CMD = "phase4_cmd"
    }
}
