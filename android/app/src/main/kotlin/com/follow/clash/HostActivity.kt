package com.follow.clash

import android.content.Intent
import android.os.Bundle
import android.util.Log
import com.follow.clash.plugins.AppPlugin
import com.follow.clash.plugins.Phase4PerfPlugin
import com.follow.clash.plugins.ServicePlugin
import com.follow.clash.plugins.TilePlugin
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob

class HostActivity : FlutterActivity(),
    CoroutineScope by CoroutineScope(SupervisorJob() + Dispatchers.Default) {

    private val profileLinks = ProfileLinkInbox()
    private var linkChannel: EventChannel? = null

    private fun takeProfileLink(source: Intent?, restored: Boolean = false) {
        if (source?.action != Intent.ACTION_VIEW) return
        val uri = source.data ?: return
        // Flutter and other plugins must never receive a subscription as a
        // route or log its query parameters, even for malformed app links.
        source.data = null
        profileLinks.accept(
            view = true,
            history = restored || source.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0,
            scheme = uri.scheme,
            authority = uri.encodedAuthority,
            data = uri.toString(),
        )
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        takeProfileLink(intent, restored = savedInstanceState != null)
        super.onCreate(savedInstanceState)
        if (Phase4PerfGate.enabled(this)) {
            handlePhase4Intent(intent)
        }
    }

    override fun onNewIntent(intent: Intent) {
        takeProfileLink(intent)
        super.onNewIntent(intent)
        setIntent(intent)
        if (Phase4PerfGate.enabled(this)) {
            handlePhase4Intent(intent)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        linkChannel = EventChannel(flutterEngine.dartExecutor.binaryMessenger, "slclash/profile-links").also {
            it.setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    profileLinks.attach(events::success)
                }

                override fun onCancel(arguments: Any?) = profileLinks.clear()
            })
        }
        flutterEngine.plugins.add(AppPlugin())
        flutterEngine.plugins.add(ServicePlugin())
        flutterEngine.plugins.add(TilePlugin())
        if (Phase4PerfGate.enabled(this)) {
            flutterEngine.plugins.add(Phase4PerfPlugin())
        }
        State.flutterEngine = flutterEngine
    }

    override fun onDestroy() {
        profileLinks.clear()
        linkChannel?.setStreamHandler(null)
        linkChannel = null
        State.flutterEngine = null
        super.onDestroy()
    }

    private fun handlePhase4Intent(intent: Intent?) {
        val cmd = intent?.getStringExtra(EXTRA_CMD) ?: return
        val extras = HashMap<String, String>()
        extras["cmd"] = cmd
        intent.extras?.keySet()?.forEach { key ->
            intent.getStringExtra(key)?.let { extras[key] = it }
        }
        val plugin = State.flutterEngine?.plugin<Phase4PerfPlugin>()
        if (plugin == null) {
            Log.w(TAG, "drop cmd=$cmd engine=${State.flutterEngine != null}")
            return
        }
        plugin.dispatch(cmd, extras)
    }

    companion object {
        private const val TAG = "Phase4Perf"
        const val EXTRA_CMD = "phase4_cmd"
    }
}
