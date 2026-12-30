package com.follow.clash.plugins

import android.Manifest
import android.app.Activity
import android.app.ActivityManager
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.ComponentInfo
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.VpnService
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.ContextCompat.getSystemService
import androidx.core.content.FileProvider
import androidx.core.content.pm.ShortcutInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import androidx.core.graphics.drawable.IconCompat
import androidx.core.net.toUri
import com.android.tools.smali.dexlib2.dexbacked.DexBackedDexFile
import com.slclash.app.BuildConfig
import com.follow.clash.common.BetaDiagnostics
import com.follow.clash.common.Components
import com.follow.clash.common.GlobalState
import com.follow.clash.common.QuickAction
import com.follow.clash.LaunchTheme
import com.follow.clash.service.VpnController
import com.follow.clash.service.modules.NotificationModule
import com.follow.clash.common.quickIntent
import com.follow.clash.getPackageIconPath
import com.follow.clash.models.Package
import com.follow.clash.showToast
import com.google.gson.Gson
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.Result
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineExceptionHandler
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlin.coroutines.resume
import java.io.File
import java.lang.ref.WeakReference
import java.util.zip.ZipFile

class AppPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityAware {

    companion object {
        const val VPN_PERMISSION_REQUEST_CODE = 1001
        const val NOTIFICATION_PERMISSION_REQUEST_CODE = 1002
        private const val INSTALL_PERMISSION_REQUEST_CODE = 1003
        private val launcherLock = Mutex()
        private val launcherIcons by lazy { LauncherIcons.forApp(GlobalState.application) }
        private var shortcutLabel: String? = null
    }

    private var activityRef: WeakReference<Activity>? = null

    private lateinit var channel: MethodChannel
    private var diagnostics: MethodChannel? = null

    private lateinit var scope: CoroutineScope
    private val homeWifi = HomeWifiRequest()
    private val pendingInstall = PendingInstall()
    private var installPermission: Result? = null

    private var pendingVpnConsent: CompletableDeferred<Boolean>? = null

    private var requestNotificationCallback: (() -> Unit)? = null

    private val packagesLock = Any()
    private var cachedPackages: List<Package> = emptyList()
    private var cachedPackagesAt = 0L

    private val skipPrefixList = listOf(
        "com.google",
        "com.android.chrome",
        "com.android.vending",
        "com.microsoft",
        "com.apple",
        "com.zhiliaoapp.musically", // Banned by China
    )

    private val chinaAppPrefixList = listOf(
        "com.tencent",
        "com.alibaba",
        "com.umeng",
        "com.qihoo",
        "com.ali",
        "com.alipay",
        "com.amap",
        "com.sina",
        "com.weibo",
        "com.vivo",
        "com.xiaomi",
        "com.huawei",
        "com.taobao",
        "com.secneo",
        "s.h.e.l.l",
        "com.stub",
        "com.kiwisec",
        "com.secshell",
        "com.wrapper",
        "cn.securitystack",
        "com.mogosec",
        "com.secoen",
        "com.netease",
        "com.mx",
        "com.qq.e",
        "com.baidu",
        "com.bytedance",
        "com.bugly",
        "com.miui",
        "com.oppo",
        "com.coloros",
        "com.iqoo",
        "com.meizu",
        "com.gionee",
        "cn.nubia",
        "com.oplus",
        "andes.oplus",
        "com.unionpay",
        "cn.wps"
    )

    private val chinaAppRegex by lazy {
        ("(" + chinaAppPrefixList.joinToString("|").replace(".", "\\.") + ").*").toRegex()
    }

    private var isBlockNotification: Boolean = false

    override fun onMethodCall(call: MethodCall, rawResult: Result) {
        val result = MainThreadResult(rawResult)
        when (call.method) {
            "moveTaskToBack" -> {
                activityRef?.get()?.moveTaskToBack(true)
                result.success(true)
            }

            "wasUpdated" -> {
                val packageInfo = GlobalState.application.packageManager.getPackageInfo(
                    GlobalState.application.packageName,
                    0
                )
                result.success(packageInfo.lastUpdateTime > packageInfo.firstInstallTime)
            }

            "updateExcludeFromRecents" -> {
                val value = call.argument<Boolean>("value")
                updateExcludeFromRecents(value)
                result.success(true)
            }

            "updateKeepVpnOnTaskRemoved" -> {
                val value = call.argument<Boolean>("value") == true
                VpnController.setKeepVpnOnTaskRemoved(GlobalState.application, value)
                result.success(true)
            }

            "syncLaunchTheme" -> {
                LaunchTheme.save(
                    GlobalState.application,
                    requireNotNull(call.argument<String>("mode")),
                    requireNotNull(call.argument<Boolean>("pureBlack")),
                    requireNotNull(call.argument<Number>("light")).toInt(),
                    requireNotNull(call.argument<Number>("dark")).toInt(),
                )
                result.success(null)
            }
            "getLauncherIcon", "setLauncherIcon", "initShortcuts" -> handleLauncher(call, result)

            "getPackages" -> {
                val refresh = (call.arguments as? Map<*, *>)?.get("refresh") == true
                scope.launch {
                    try {
                        result.success(getPackagesToJson(refresh))
                    } catch (t: Throwable) {
                        result.error("APP_PLUGIN_ERROR", t.message, null)
                    }
                }
            }

            "getChinaPackageNames" -> {
                val refresh = (call.arguments as? Map<*, *>)?.get("refresh") == true
                scope.launch {
                    try {
                        result.success(getChinaPackageNames(refresh))
                    } catch (t: Throwable) {
                        result.error("APP_PLUGIN_ERROR", t.message, null)
                    }
                }
            }

            "getPackageIcon" -> {
                handleGetPackageIcon(call, result)
            }

            "tip" -> {
                val message = call.argument<String>("message")
                tip(message)
                result.success(true)
            }

            "openAppSettings" -> {
                result.success(openAppSettings())
            }

            "isScreenOn" -> {
                result.success(isScreenOn())
            }

            "isPowerSaveMode" -> {
                result.success(isPowerSaveMode())
            }

            "isActiveNetworkMetered" -> {
                result.success(isActiveNetworkMetered())
            }

            "isActiveNetworkCellular" -> {
                result.success(isActiveNetworkCellular())
            }

            "homeWifi" -> homeWifi.read(activityRef?.get(), call.arguments == true, result)
            "prepareUpdateInstall" -> prepareUpdateInstall(result)
            "installApk" -> {
                installApk(call.arguments as? Map<*, *>, result)
            }

            else -> {
                result.notImplemented()
            }
        }
    }

    private fun handleGetPackageIcon(call: MethodCall, result: Result) {
        scope.launch {
            try {
                val packageName = call.argument<String>("packageName")
                if (packageName == null) {
                    result.success("")
                    return@launch
                }
                val path = GlobalState.application.packageManager.getPackageIconPath(packageName)
                result.success(path)
            } catch (t: Throwable) {
                result.error("APP_PLUGIN_ERROR", t.message, null)
            }
        }
    }

    private fun handleLauncher(call: MethodCall, result: Result) {
        val argument = call.arguments as? String
        if (call.method == "setLauncherIcon" && (argument == null || argument !in LauncherIcons.aliases)) {
            return result.error("invalid_icon", "Unknown launcher icon", null)
        }
        // Queue calls in channel order, including the startup shortcut refresh.
        scope.launch(start = CoroutineStart.UNDISPATCHED) {
            try {
                val value = launcherLock.withLock {
                    withContext(Dispatchers.IO) {
                        when (call.method) {
                            "initShortcuts" -> {
                                shortcutLabel = requireNotNull(argument)
                                initShortcuts(argument, launcherIcons.current())
                            }
                            "setLauncherIcon" -> launcherIcons.select(requireNotNull(argument)) { id ->
                                runCatching {
                                    val app = GlobalState.application
                                    app.sendBroadcast(Intent(NotificationModule.ICON_CHANGED).setPackage(app.packageName))
                                }
                                shortcutLabel?.let { label ->
                                    // A shortcut quota must not invalidate a successful icon change.
                                    runCatching { initShortcuts(label, id) }
                                }
                            }
                            else -> launcherIcons.current()
                        }
                    }
                }
                result.success(value)
            } catch (error: Exception) {
                result.error("launcher_unavailable", error.message, null)
            }
        }
    }

    private fun initShortcuts(label: String, id: String): Boolean {
        val app = GlobalState.application
        val launcher = LauncherIcons.component(app, id)
        val icon = app.packageManager.getActivityInfo(launcher, 0).iconResource
        val shortcut = with(ShortcutInfoCompat.Builder(GlobalState.application, "toggle")) {
            setActivity(launcher)
            setShortLabel(label)
            setIcon(
                IconCompat.createWithResource(
                    GlobalState.application,
                    icon,
                )
            )
            setIntent(QuickAction.TOGGLE.quickIntent)
            build()
        }
        return ShortcutManagerCompat.setDynamicShortcuts(
            GlobalState.application, listOf(shortcut)
        )
    }

    private fun tip(message: String?) {
        GlobalState.application.showToast(message)
    }

    private fun powerManager(): PowerManager? {
        return getSystemService(GlobalState.application, PowerManager::class.java)
    }

    private fun isScreenOn(): Boolean {
        return powerManager()?.isInteractive ?: true
    }

    private fun isPowerSaveMode(): Boolean {
        return powerManager()?.isPowerSaveMode ?: false
    }

    private fun connectivityManager(): ConnectivityManager? {
        return getSystemService(GlobalState.application, ConnectivityManager::class.java)
    }

    private fun isActiveNetworkMetered(): Boolean {
        return try {
            connectivityManager()?.isActiveNetworkMetered ?: true
        } catch (_: Exception) {
            true
        }
    }

    private fun isActiveNetworkCellular(): Boolean {
        return try {
            val cm = connectivityManager() ?: return true
            val network = cm.activeNetwork ?: return true
            val caps = cm.getNetworkCapabilities(network) ?: return true
            caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR)
        } catch (_: Exception) {
            true
        }
    }

    private fun openAppSettings(): Boolean {
        return try {
            val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                data = "package:${GlobalState.application.packageName}".toUri()
            }
            activityRef?.get()?.startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun prepareUpdateInstall(result: Result) {
        val activity = activityRef?.get()
        if (activity == null || activity.packageName != "com.slclash.app" || installPermission != null) {
            result.success(false)
            return
        }
        try {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || activity.packageManager.canRequestPackageInstalls()) {
                result.success(true)
                return
            }
            installPermission = result
            activity.startActivityForResult(
                Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, "package:${activity.packageName}".toUri()),
                INSTALL_PERMISSION_REQUEST_CODE,
            )
        } catch (_: Exception) {
            installPermission = null
            result.success(false)
        }
    }

    private fun finishInstallPermission(allowed: Boolean) {
        val reply = installPermission
        installPermission = null
        reply?.success(allowed)
    }

    private fun installApk(args: Map<*, *>?, result: Result) {
        val app = GlobalState.application
        val owner = activityRef
        if (args == null || app.packageName != "com.slclash.app") {
            result.success("rejected")
            return
        }
        val initialActivity = owner?.get()
        if (initialActivity == null || initialActivity.isFinishing || initialActivity.isDestroyed) {
            result.success("unavailable")
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val canInstall = runCatching { app.packageManager.canRequestPackageInstalls() }.getOrDefault(false)
            if (!canInstall) {
                val outcome = try {
                    val settingsIntent = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES).apply {
                        data = "package:${app.packageName}".toUri()
                    }
                    initialActivity.startActivity(settingsIntent)
                    "permissionRequired"
                } catch (_: Exception) {
                    "unavailable"
                }
                result.success(outcome)
                return
            }
        }
        val reply: (String) -> Unit = result::success
        if (!pendingInstall.begin(reply)) {
            result.success("unavailable")
            return
        }
        scope.launch(Dispatchers.IO) {
            val apkFile = try {
                claimUpdateApk(
                    app.cacheDir,
                    args["path"] as? String,
                    args["sha256"] as? String,
                    args["versionName"] as? String,
                    { file, version ->
                        app.packageManager.acceptsRelease(file, version, (args["versionCode"] as? Number)?.toLong())
                    },
                )
            } catch (_: Exception) {
                null
            }
            var launched = false
            try {
                withContext(Dispatchers.Main.immediate) {
                    if (!pendingInstall.owns(reply)) return@withContext
                    val activity = owner.get()
                    val outcome = when {
                        activityRef !== owner || activity == null || activity.isFinishing ||
                            activity.isDestroyed -> "unavailable"
                        apkFile == null -> "rejected"
                        else -> launchInstaller(activity, apkFile)
                    }
                    launched = outcome == "launched"
                    pendingInstall.complete(reply, outcome)
                }
            } finally {
                if (!launched) apkFile?.delete()
            }
        }.invokeOnCompletion {
            pendingInstall.complete(reply, "unavailable")
        }
    }

    private fun launchInstaller(activity: Activity, apkFile: File): String {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val canInstall = GlobalState.application.packageManager.canRequestPackageInstalls()
                if (!canInstall) {
                    val settingsIntent = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES).apply {
                        data = "package:${GlobalState.application.packageName}".toUri()
                    }
                    activity.startActivity(settingsIntent)
                    return "permissionRequired"
                }
            }

            val uri = FileProvider.getUriForFile(
                GlobalState.application,
                "${GlobalState.application.packageName}.fileprovider",
                apkFile
            )
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            activity.startActivity(intent)
            "launched"
        } catch (_: Exception) {
            "unavailable"
        }
    }

    @Suppress("DEPRECATION")
    private fun updateExcludeFromRecents(value: Boolean?) {
        val enabled = value == true
        VpnController.setExcludeFromRecents(GlobalState.application, enabled)
        val activityTaskId = activityRef?.get()?.taskId ?: return
        val am = getSystemService(GlobalState.application, ActivityManager::class.java)
        val task = am?.appTasks?.firstOrNull {
            runCatching {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    it.taskInfo.taskId == activityTaskId
                } else {
                    it.taskInfo.id == activityTaskId
                }
            }.getOrDefault(false)
        }
        runCatching { task?.setExcludeFromRecents(enabled) }
    }


    private fun getPackages(refresh: Boolean = false): List<Package> {
        synchronized(packagesLock) {
            val now = android.os.SystemClock.elapsedRealtime()
            if (!refresh && cachedPackages.isNotEmpty() && now - cachedPackagesAt < 10_000L) {
                return cachedPackages
            }
            val packageManager = GlobalState.application.packageManager ?: return emptyList()
            val loaded = packageManager.getInstalledPackages(PackageManager.GET_META_DATA or PackageManager.GET_PERMISSIONS)
                .filter {
                    it.packageName != GlobalState.application.packageName && it.packageName != "android"
                }.map {
                    Package(
                        packageName = it.packageName,
                        label = it.applicationInfo?.loadLabel(packageManager).toString(),
                        system = (it.applicationInfo?.flags?.and(ApplicationInfo.FLAG_SYSTEM)) != 0,
                        lastUpdateTime = it.lastUpdateTime,
                        internet = it.requestedPermissions?.contains(Manifest.permission.INTERNET) == true,
                    )
                }
            cachedPackages = loaded
            cachedPackagesAt = android.os.SystemClock.elapsedRealtime()
            return loaded
        }
    }

    private suspend fun getPackagesToJson(refresh: Boolean = false): String {
        return withContext(Dispatchers.Default) {
            Gson().toJson(getPackages(refresh))
        }
    }

    private suspend fun getChinaPackageNames(refresh: Boolean = false): String {
        return withContext(Dispatchers.Default) {
            val packages: List<String> =
                getPackages(refresh).map { it.packageName }.filter { isChinaPackage(it) }
            Gson().toJson(packages)
        }
    }

    fun invokeRequestNotificationCallback() {
        val callback = synchronized(this) {
            requestNotificationCallback.also { requestNotificationCallback = null }
        }
        callback?.invoke()
    }

    suspend fun prepareVpnAwait(needPrepare: Boolean): Boolean =
        withContext(Dispatchers.Main.immediate) {
            if (!needPrepare) return@withContext true
            if (pendingVpnConsent != null) return@withContext false
            val intent = VpnService.prepare(GlobalState.application) ?: return@withContext true
            val activity = activityRef?.get()?.takeIf { !it.isFinishing && !it.isDestroyed }
                ?: return@withContext false
            val consent = CompletableDeferred<Boolean>()
            pendingVpnConsent = consent
            try {
                val started = runCatching {
                    activity.startActivityForResult(intent, VPN_PERMISSION_REQUEST_CODE)
                }.isSuccess
                if (!started) return@withContext false
                consent.await()
            } finally {
                pendingVpnConsent = null
            }
        }

    suspend fun requestNotificationsPermissionAwait(): Boolean =
        withContext(Dispatchers.Main.immediate) {
            activityRef?.get()?.takeIf { !it.isFinishing && !it.isDestroyed }
                ?: return@withContext false
            suspendCancellableCoroutine { cont ->
                val callback: () -> Unit = {
                    if (cont.isActive) cont.resume(true)
                }
                cont.invokeOnCancellation {
                    synchronized(this@AppPlugin) {
                        if (requestNotificationCallback === callback) {
                            requestNotificationCallback = null
                        }
                    }
                }
                runCatching {
                    requestNotificationsPermission(callback)
                }.onFailure {
                    synchronized(this@AppPlugin) {
                        if (requestNotificationCallback === callback) {
                            requestNotificationCallback = null
                        }
                    }
                    if (cont.isActive) cont.resume(false)
                }
            }
        }

    fun requestNotificationsPermission(callBack: () -> Unit) {
        synchronized(this) {
            requestNotificationCallback?.invoke()
            requestNotificationCallback = callBack
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val permission = ContextCompat.checkSelfPermission(
                GlobalState.application, Manifest.permission.POST_NOTIFICATIONS
            )
            if (permission == PackageManager.PERMISSION_GRANTED || isBlockNotification) {
                invokeRequestNotificationCallback()
                return
            }
            val activity = activityRef?.get()?.takeIf { !it.isFinishing && !it.isDestroyed }
            if (activity == null) {
                invokeRequestNotificationCallback()
                return
            }
            ActivityCompat.requestPermissions(
                activity,
                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                NOTIFICATION_PERMISSION_REQUEST_CODE
            )
            return
        } else {
            invokeRequestNotificationCallback()
        }
    }

    @Suppress("DEPRECATION")
    private fun isChinaPackage(packageName: String): Boolean {
        val packageManager = GlobalState.application.packageManager ?: return false
        skipPrefixList.forEach {
            if (packageName == it || packageName.startsWith("$it.")) return false
        }
        val packageManagerFlags =
            PackageManager.MATCH_UNINSTALLED_PACKAGES or PackageManager.GET_ACTIVITIES or PackageManager.GET_SERVICES or PackageManager.GET_RECEIVERS or PackageManager.GET_PROVIDERS
        if (packageName.matches(chinaAppRegex)) {
            return true
        }
        try {
            val packageInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.getPackageInfo(
                    packageName, PackageManager.PackageInfoFlags.of(packageManagerFlags.toLong())
                )
            } else {
                packageManager.getPackageInfo(
                    packageName, packageManagerFlags
                )
            }
            mutableListOf<ComponentInfo>().apply {
                packageInfo.services?.let { addAll(it) }
                packageInfo.activities?.let { addAll(it) }
                packageInfo.receivers?.let { addAll(it) }
                packageInfo.providers?.let { addAll(it) }
            }.forEach {
                if (it.name.matches(chinaAppRegex)) return true
            }
            packageInfo.applicationInfo?.publicSourceDir?.let {
                ZipFile(File(it)).use {
                    for (packageEntry in it.entries()) {
                        if (!(packageEntry.name.startsWith("classes") && packageEntry.name.endsWith(
                                ".dex"
                            ))
                        ) {
                            continue
                        }
                        if (packageEntry.size > 15000000) {
                            return true
                        }
                        val input = it.getInputStream(packageEntry).buffered()
                        val dexFile = try {
                            DexBackedDexFile.fromInputStream(null, input)
                        } catch (e: Exception) {
                            return false
                        }
                        for (clazz in dexFile.classes) {
                            val clazzName =
                                clazz.type.substring(1, clazz.type.length - 1).replace("/", ".")
                                    .replace("$", ".")
                            if (clazzName.matches(chinaAppRegex)) return true
                        }
                    }
                }
            }
        } catch (_: Exception) {
            return false
        }
        return false
    }

    override fun onAttachedToEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        scope = CoroutineScope(
            SupervisorJob() + Dispatchers.Default + CoroutineExceptionHandler { _, error ->
                GlobalState.log("AppPlugin coroutine error: ${error.message}")
            }
        )
        channel = MethodChannel(flutterPluginBinding.binaryMessenger, Components.APP_CHANNEL)
        channel.setMethodCallHandler(this)
        if (BuildConfig.BETA_DIAGNOSTICS) {
            diagnostics = MethodChannel(flutterPluginBinding.binaryMessenger, "slclash/beta_diagnostics")
                .apply { setMethodCallHandler(::onDiagnosticCall) }
        }
    }

    private fun onDiagnosticCall(call: MethodCall, rawResult: Result) {
        val result = MainThreadResult(rawResult)
        when (call.method) {
            "record" -> {
                val args = call.arguments as? Map<*, *>
                val event = args?.get("event") as? String
                if (event != null) runCatching {
                    val count = args["count"] ?: 1
                    if (count is Int || count is Long) {
                        BetaDiagnostics.record(event, (args["durationMs"] as? Number)?.toLong(), (count as Number).toLong())
                    }
                }
                result.success(BetaDiagnostics.collectionEnabled())
            }
            "begin", "end", "finish" -> {
                val args = call.arguments as? Map<*, *>
                val operation = args?.get("operation") as? String
                val ticket = args?.get("ticket")
                if (operation != null && (ticket is Long || ticket is Int)) runCatching {
                    val event = if (call.method == "finish") args["event"] as? String ?: return@runCatching else null
                    BetaDiagnostics.boundary(operation, (ticket as Number).toLong(), call.method == "begin",
                        event, (args["durationMs"] as? Number)?.toLong())
                }
                result.success(BetaDiagnostics.collectionEnabled())
            }
            "read", "clear", "setEnabled" -> {
                val enable = if (call.method == "setEnabled") {
                    call.arguments as? Boolean ?: return result.error("invalid", null, null)
                } else null
                BetaDiagnostics.query(GlobalState.application, enable, call.method == "clear") {
                    if (it == null) result.error("unavailable", null, null) else result.success(it)
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun releasePendingActivityRequests() {
        homeWifi.finish(null)
        finishInstallPermission(false)
        pendingVpnConsent?.complete(false)
        invokeRequestNotificationCallback()
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        releasePendingActivityRequests()
        pendingInstall.cancel()
        diagnostics?.setMethodCallHandler(null)
        diagnostics = null
        channel.setMethodCallHandler(null)
        scope.cancel()
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activityRef = WeakReference(binding.activity)
        binding.addActivityResultListener(::onActivityResult)
        binding.addRequestPermissionsResultListener(::onRequestPermissionsResultListener)
        runCatching {
            if (VpnController.isExcludeFromRecents(GlobalState.application)) {
                updateExcludeFromRecents(true)
            }
        }
    }

    override fun onDetachedFromActivityForConfigChanges() {
        releasePendingActivityRequests()
        activityRef = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        onAttachedToActivity(binding)
    }

    override fun onDetachedFromActivity() {
        releasePendingActivityRequests()
        channel.invokeMethod("exit", null)
        activityRef = null
    }

    private fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode == INSTALL_PERMISSION_REQUEST_CODE) {
            finishInstallPermission(runCatching {
                Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
                    GlobalState.application.packageManager.canRequestPackageInstalls()
            }.getOrDefault(false))
            return true
        }
        if (requestCode == VPN_PERMISSION_REQUEST_CODE) {
            pendingVpnConsent?.complete(resultCode == FlutterActivity.RESULT_OK)
            return true
        }
        return false
    }

    private fun onRequestPermissionsResultListener(
        requestCode: Int, permissions: Array<String>, grantResults: IntArray
    ): Boolean {
        if (requestCode == HomeWifiRequest.CODE) {
            homeWifi.finish(activityRef?.get())
            return true
        }
        if (requestCode != NOTIFICATION_PERMISSION_REQUEST_CODE) return false
        isBlockNotification = true
        invokeRequestNotificationCallback()
        return true
    }
}
