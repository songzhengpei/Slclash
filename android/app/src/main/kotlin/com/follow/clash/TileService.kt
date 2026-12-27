package com.follow.clash

import android.annotation.SuppressLint
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService as AndroidTileService
import com.follow.clash.common.Phase4Mark
import com.follow.clash.common.QuickAction
import com.follow.clash.common.quickIntent
import com.follow.clash.common.toPendingIntent
import com.follow.clash.service.RunState
import com.follow.clash.service.VpnController
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

class TileService : AndroidTileService() {
    private var scope: CoroutineScope? = null

    private fun updateTile(runState: RunState) {
        Phase4Mark.emit(
            "vpn_tile_state",
            mapOf("run_state" to runState, "session_state" to VpnController.sessionSnapshot.state),
        )
        qsTile?.apply {
            state = when (runState) {
                RunState.START -> Tile.STATE_ACTIVE
                RunState.PENDING -> Tile.STATE_UNAVAILABLE
                RunState.STOP -> Tile.STATE_INACTIVE
            }
            updateTile()
        }
    }

    override fun onStartListening() {
        super.onStartListening()
        scope?.cancel()
        scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
        scope?.launch {
            VpnController.ensureInitialized(applicationContext)
            VpnController.runStateFlow.collect {
                updateTile(it)
            }
        }
    }

    @SuppressLint("StartActivityAndCollapseDeprecated")
    private fun handleToggle() {
        Phase4Mark.emit(
            "vpn_action_requested",
            mapOf("action" to "toggle", "source" to "tile", "run_state" to VpnController.runStateFlow.value),
        )
        val intent = QuickAction.TOGGLE.quickIntent
        val pendingIntent = intent.toPendingIntent
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startActivityAndCollapse(pendingIntent)
        } else {
            @Suppress("DEPRECATION") startActivityAndCollapse(intent)
        }
    }

    override fun onClick() {
        super.onClick()
        handleToggle()
    }

    override fun onStopListening() {
        scope?.cancel()
        scope = null
        super.onStopListening()
    }
}