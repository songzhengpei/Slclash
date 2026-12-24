package com.follow.clash.service.modules

import com.follow.clash.common.ServiceLabels
import android.app.NotificationManager
import android.app.Service
import android.app.Service.STOP_FOREGROUND_REMOVE
import android.content.Intent
import android.graphics.Bitmap
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.content.getSystemService
import androidx.core.graphics.drawable.toBitmap
import com.follow.clash.common.Components
import com.follow.clash.common.GlobalState
import com.follow.clash.common.Phase4Mark
import com.follow.clash.common.QuickAction
import com.follow.clash.common.quickIntent
import com.follow.clash.common.receiveBroadcastFlow
import com.follow.clash.common.startForeground
import com.follow.clash.common.tickerFlow
import com.follow.clash.common.toPendingIntent
import com.follow.clash.core.Core
import com.follow.clash.service.R
import com.follow.clash.service.State
import com.follow.clash.service.models.NotificationParams
import com.follow.clash.service.models.getSpeedTrafficText
import com.follow.clash.service.models.notificationStopData
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.onStart
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.launch

internal data class NotificationArtwork(val alias: String?, val icon: Bitmap?) {
    val accent = NotificationModule.accentForAlias(alias)
}

internal data class ExtendedNotificationParams(
    val title: String,
    val stopText: String,
    val onlyStatisticsProxy: Boolean,
    val contentText: String,
    val stopData: String?,
    val artwork: NotificationArtwork,
)

private fun NotificationParams.extended(artwork: NotificationArtwork) = ExtendedNotificationParams(
        title, stopText, onlyStatisticsProxy, Core.getSpeedTrafficText(onlyStatisticsProxy),
        State.snapshot.notificationStopData(), artwork,
    )

class NotificationModule(private val service: Service) : Module() {
    companion object {
        const val REFRESH_INTERVAL_MILLIS = 10_000L
        const val ICON_CHANGED = "com.follow.clash.LAUNCHER_ICON_CHANGED"

        internal fun accentForAlias(alias: String?): Int = when (alias?.substringAfterLast("Launcher")?.take(2)) {
            "04" -> 0xff00867d.toInt()
            "06" -> 0xff586985.toInt()
            "09" -> 0xffd91046.toInt()
            "10" -> 0xfffa682d.toInt()
            else -> 0xff515ae7.toInt()
        }

        private fun artwork(service: Service): NotificationArtwork {
            val pm = service.packageManager
            val component = runCatching {
                pm.getLaunchIntentForPackage(service.packageName)?.component
            }.getOrNull()
            // Load the activity alias, not the package's fixed application icon.
            // Keep an icon lookup failure from preventing VPN startup.
            val bitmap = component?.let {
                runCatching {
                    val side = (48 * service.resources.displayMetrics.density).toInt().coerceIn(1, 144)
                    pm.getActivityIcon(it).toBitmap(side, side, Bitmap.Config.ARGB_8888)
                }.getOrNull()
            }
            return NotificationArtwork(component?.className, bitmap)
        }

        fun showLoadingNotification(service: Service) {
            val intent = Intent().setComponent(Components.MAIN_ACTIVITY)
            val notification = NotificationCompat.Builder(
                service,
                GlobalState.NOTIFICATION_CHANNEL,
            ).apply {
                setSmallIcon(R.drawable.ic_service)
                val image = artwork(service)
                setColor(image.accent)
                setLargeIcon(image.icon)
                setContentTitle(ServiceLabels.brand)
                setContentText(ServiceLabels.startingService)
                setContentIntent(intent.toPendingIntent)
                setPriority(NotificationCompat.PRIORITY_DEFAULT)
                setCategory(NotificationCompat.CATEGORY_SERVICE)
                setOngoing(true)
                setOnlyAlertOnce(true)
            }.build()
            service.startForeground(notification)
        }
    }

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private var job: Job? = null
    private var foregroundStarted = false
    private var lastParams: ExtendedNotificationParams? = null

    override suspend fun onInstall() {
        job = scope.launch {
            val screenFlow = service.receiveBroadcastFlow {
                addAction(Intent.ACTION_SCREEN_ON)
                addAction(Intent.ACTION_SCREEN_OFF)
            }.map { intent ->
                intent.action == Intent.ACTION_SCREEN_ON
            }.onStart {
                emit(isScreenOn())
            }

            val initial = artwork(service)
            update((State.notificationParamsFlow.value ?: NotificationParams()).extended(initial), true)
            // The VPN runs in another process. Resolve the enabled alias only
            // at startup and on changes, never on the traffic ticker.
            val images = service.receiveBroadcastFlow {
                addAction(ICON_CHANGED)
            }.map { artwork(service) }.onStart { emit(initial) }

            val ticks = tickerFlow(REFRESH_INTERVAL_MILLIS).onEach {
                Phase4Mark.emit("notification_tick")
            }
            combine(
                ticks, State.notificationParamsFlow, screenFlow, images
            ) { _, params, screenOn, image ->
                if (screenOn && params != null) {
                    Phase4Mark.emit("notification_evaluated", mapOf("screen_on" to true))
                    params.extended(image)
                } else {
                    null
                }
            }.filter { params -> params != null }
                .distinctUntilChanged()
                .collect { params ->
                    update(params!!)
                }
        }
    }

    private fun isScreenOn(): Boolean {
        val pm = service.getSystemService<PowerManager>()
        return when (pm != null) {
            true -> pm.isInteractive
            false -> true
        }
    }

    private val notificationBuilder: NotificationCompat.Builder by lazy {
        val intent = Intent().setComponent(Components.MAIN_ACTIVITY)

        NotificationCompat.Builder(
            service, GlobalState.NOTIFICATION_CHANNEL
        ).apply {
            setSmallIcon(R.drawable.ic_service)
            setContentTitle(ServiceLabels.brand)
            setContentIntent(intent.toPendingIntent)
            setPriority(NotificationCompat.PRIORITY_LOW)
            setCategory(NotificationCompat.CATEGORY_SERVICE)
            setOngoing(true)
            setShowWhen(true)
            setOnlyAlertOnce(true)
//            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
//                setRequestPromotedOngoing(true)
//            }
        }
    }


    private fun resolvePriority(forceForeground: Boolean): Int {
        return if (forceForeground) {
            NotificationCompat.PRIORITY_DEFAULT
        } else {
            NotificationCompat.PRIORITY_LOW
        }
    }

    private fun update(params: ExtendedNotificationParams, forceForeground: Boolean = false) {
        val shouldStartForeground = forceForeground || !foregroundStarted
        if (!shouldStartForeground && lastParams == params) return
        lastParams = params

        val notification = with(notificationBuilder) {
            setPriority(resolvePriority(forceForeground))
            setColor(params.artwork.accent)
            setLargeIcon(params.artwork.icon)
            setContentTitle(params.title)
            setContentText(params.contentText)
            clearActions()
            params.stopData?.let { target ->
                val stop = QuickAction.STOP.quickIntent.setData(Uri.parse(target))
                addAction(0, params.stopText, stop.toPendingIntent)
            }
            build()
        }

        if (shouldStartForeground) {
            service.startForeground(notification)
            foregroundStarted = true
            Phase4Mark.emit(
                "notification_updated",
                mapOf("operation" to "start_foreground", "forced" to forceForeground),
            )
            return
        }

        service.getSystemService<NotificationManager>()
            ?.notify(GlobalState.NOTIFICATION_ID, notification)
        Phase4Mark.emit("notification_updated", mapOf("operation" to "notify"))
    }

    override suspend fun onUninstall() {
        job?.cancelAndJoin()
        job = null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            service.stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            service.stopForeground(true)
        }
        scope.cancel()
    }
}
