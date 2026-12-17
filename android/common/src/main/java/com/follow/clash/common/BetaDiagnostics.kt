package com.follow.clash.common

import android.app.ActivityManager
import android.app.Application
import android.app.ApplicationExitInfo
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import android.os.Process
import android.os.SystemClock
import android.system.Os
import androidx.core.content.ContextCompat
import java.io.File
import java.util.concurrent.ScheduledThreadPoolExecutor
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicLong

/** Per-process, bounded producer. Business callers never wait for a file lock.
 * A delayed flush only exists while data is pending. */
internal class DiagnosticQueue(
    private val schedule: (Runnable) -> Unit,
    private val append: (Batch) -> Unit,
) {
    private var generation = 0L
    private val events = ArrayList<Observation>()
    private val boundaries = ArrayList<Boundary>()
    private var lost = 0
    private var scheduled = false
    private val stops = ExplicitStopObserver()

    @Synchronized
    fun switchTo(next: Long) {
        if (generation == next) return
        generation = next
        stops.reset()
        events.clear()
        boundaries.clear()
        lost = 0
    }

    @Synchronized
    fun mark(remote: Boolean, name: String, fields: Map<String, Any?>): Boolean {
        val kind = DiagnosticEvent.fromMark(name, fields)
        if (generation != 0L && remote && stops.unexpectedRestart(name, fields)) {
            offer(DiagnosticEvent.vpnUnexpectedRestart)
        }
        if (kind != null) offer(kind)
        return kind != null
    }

    @Synchronized
    fun offer(event: DiagnosticEvent, duration: Int = -1, at: Long = System.currentTimeMillis()) {
        if (generation == 0L) return
        if (events.size < 256) {
            events.add(Observation(event, at, duration))
        } else if (lost < Int.MAX_VALUE) {
            lost++
        }
        wake()
    }

    @Synchronized
    fun boundary(change: Boundary) {
        if (generation == 0L) return
        if (boundaries.size < 512) {
            boundaries.add(change)
        } else if (lost < Int.MAX_VALUE) {
            lost++
        }
        wake()
    }

    private fun wake() {
        if (!scheduled) {
            scheduled = true
            schedule(Runnable {
                synchronized(this) { scheduled = false }
                flush()
            })
        }
    }

    // Called only by the single I/O worker, never on a lifecycle or IPC thread.
    fun flush() {
        val batch = synchronized(this) {
            if (events.isEmpty() && boundaries.isEmpty() && lost == 0) return
            Batch(generation, events.toList(), lost, boundaries.toList()).also {
                events.clear()
                boundaries.clear()
                lost = 0
            }
        }
        try {
            append(batch)
        } catch (_: Exception) {
            synchronized(this) {
                if (generation == batch.generation) {
                    lost = (lost.toLong() + batch.lost + batch.items.size + batch.boundaries.size).coerceAtMost(Int.MAX_VALUE.toLong()).toInt()
                }
            }
        }
    }

    @Synchronized
    fun pendingLosses(): Int = lost

    @Synchronized
    fun isEnabled(): Boolean = generation != 0L
}

/** Construct in the off state. A corrupt ledger can never prevent a later
 * explicit disable from deleting it, including after a cold process restart. */
internal class DiagnosticRuntime(
    private val disk: DiagnosticStore,
    schedule: (Runnable) -> Unit,
    private val remote: Boolean,
    private val pssKiB: (() -> Long)? = null,
) {
    private var nextSample = 0L

    private fun sample(now: Long): Observation? {
        val read = pssKiB ?: return null
        if (now < nextSample) return null
        nextSample = now + HOUR / 2
        val kib = read()
        if (kib <= 0) return null
        val band = memoryBands.firstOrNull { kib <= it * 1024L } ?: Int.MAX_VALUE
        return Observation(if (remote) DiagnosticEvent.remoteMemory else DiagnosticEvent.mainMemory, now, band)
    }

    val queue = DiagnosticQueue(schedule) { disk.append(it, ::sample) }
    private val nextCheck = AtomicLong(0L)

    fun mark(name: String, fields: Map<String, Any?>) = queue.mark(remote, name, fields)

    fun refresh(coldStart: Boolean = false) = queue.switchTo(
        runCatching { disk.generation(newMainProcess = coldStart && !remote) }.getOrDefault(0L),
    )

    // Fallback for missed change broadcasts. Check only on actual service
    // activity and never start a timer or perform I/O on the observer thread.
    fun shouldRefresh(now: Long): Boolean {
        val next = nextCheck.get()
        return remote && now >= next && nextCheck.compareAndSet(next, now + 30_000L)
    }

    fun query(
        enabled: Boolean?,
        clear: Boolean,
        history: () -> List<Observation>?,
    ): Map<String, Any> {
        if (!clear && enabled != false) queue.flush()
        val snapshot = disk.query(enabled, clear, history)
        queue.switchTo(snapshot.generation)
        if (clear || enabled == false) nextSample = 0L
        val missed = queue.pendingLosses()
        if (missed == 0) return snapshot.report
        val total = ((snapshot.report["lost"] as Int).toLong() + missed).coerceAtMost(Int.MAX_VALUE.toLong())
        return snapshot.report + ("lost" to total.toInt())
    }
}

object BetaDiagnostics {
    private val worker by lazy {
        ScheduledThreadPoolExecutor(1) { task -> Thread(task, "BetaDiagnostics") }.apply {
            setKeepAliveTime(15, TimeUnit.SECONDS)
            allowCoreThreadTimeOut(true)
        }
    }

    @Volatile private var runtime: DiagnosticRuntime? = null
    @Volatile private var initialized = false

    fun collectionEnabled(): Boolean? = if (initialized) runtime?.queue?.isEnabled() else null

    fun init(app: Application, enabledBuild: Boolean, version: String, build: Int, remote: Boolean) {
        worker.execute {
            runCatching {
                val files = File(app.noBackupFilesDir, "beta-diagnostics")
                if (!enabledBuild && !files.exists()) return@runCatching
                @Suppress("DEPRECATION")
                val installed = app.packageManager.getPackageInfo(app.packageName, 0).lastUpdateTime
                val disk = DiagnosticStore(files, version, build, installed, { temp, live ->
                    Os.rename(temp.path, live.path)
                })
                if (!enabledBuild) {
                    disk.purge()
                    return@runCatching
                }
                val session = DiagnosticRuntime(
                    disk, { worker.schedule(it, 500, TimeUnit.MILLISECONDS) }, remote,
                    pssKiB = { android.os.Debug.getPss() },
                )
                runtime = session
                if (remote) runCatching { listenForConsent(app, session) }
                session.refresh(coldStart = true)
                initialized = true
                session.queue.offer(if (remote) DiagnosticEvent.remoteStarted else DiagnosticEvent.mainStarted)
            }
        }
    }

    // Only an invalidation ping, never a consent value. The ledger remains
    // authoritative even if an Android vendor delays or drops the broadcast.
    private fun action(app: Application) = app.packageName + ".DIAGNOSTICS_UPDATED"

    private fun listenForConsent(app: Application, session: DiagnosticRuntime) {
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                worker.execute { session.refresh() }
            }
        }
        ContextCompat.registerReceiver(app, receiver, IntentFilter(action(app)), ContextCompat.RECEIVER_NOT_EXPORTED)
    }

    internal fun mark(name: String, fields: Map<String, Any?>) {
        val session = runtime ?: return
        if (session.mark(name, fields) && session.shouldRefresh(SystemClock.elapsedRealtime())) {
            worker.execute { session.refresh() }
        }
    }

    fun boundary(operation: String, ticket: Long, begin: Boolean) {
        if (ticket <= 0 || operation.length > 16) return
        val action = Operation.entries.singleOrNull { it.name == operation } ?: return
        runtime?.queue?.boundary(Boundary(Ticket(action, ticket), begin, System.currentTimeMillis()))
    }

    fun record(event: String, durationMs: Long?) {
        val pending = runtime?.queue ?: return
        val kind = DiagnosticEvent.fromDart(event) ?: return
        pending.offer(kind, durationBand(durationMs))
    }

    fun query(
        app: Application,
        enabled: Boolean?,
        clear: Boolean,
        callback: (Map<String, Any>?) -> Unit,
    ) {
        worker.execute {
            val result = runCatching {
                val report = checkNotNull(runtime).query(enabled, clear) { exits(app) }
                if (clear || enabled != null) {
                    runCatching { app.sendBroadcast(Intent(action(app)).setPackage(app.packageName)) }
                }
                report
            }.getOrNull()
            callback(result)
        }
    }

    private fun exits(app: Application): List<Observation>? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return null
        val am = app.getSystemService(ActivityManager::class.java) ?: return null
        val pkg = app.packageName
        return am.getHistoricalProcessExitReasons(pkg, 0, 64).mapNotNull { info ->
            if (info.realUid != Process.myUid() || info.packageUid != Process.myUid() ||
                (info.processName != pkg && info.processName != "$pkg:remote")
            ) return@mapNotNull null
            val kind = when (info.reason) {
                ApplicationExitInfo.REASON_CRASH, ApplicationExitInfo.REASON_CRASH_NATIVE -> DiagnosticEvent.exitCrash
                ApplicationExitInfo.REASON_ANR -> DiagnosticEvent.exitAnr
                ApplicationExitInfo.REASON_LOW_MEMORY -> DiagnosticEvent.exitLowMemory
                ApplicationExitInfo.REASON_USER_REQUESTED, ApplicationExitInfo.REASON_USER_STOPPED -> DiagnosticEvent.exitRequested
                ApplicationExitInfo.REASON_PACKAGE_UPDATED -> return@mapNotNull null
                else -> DiagnosticEvent.exitUnknown
            }
            Observation(kind, info.timestamp)
        }
    }
}
