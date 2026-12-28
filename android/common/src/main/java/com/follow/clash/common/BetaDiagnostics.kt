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
    @Volatile private var generation = 0L
    private val reserved = mutableSetOf<Ticket>()
    private var failedWrites = 0
    private val events = ArrayList<Observation>()
    private val boundaries = ArrayList<Boundary>()
    private var lost = 0
    private var scheduled = false
    private val stops = ExplicitStopObserver()
    private val protection = ProtectionObserver()

    @Synchronized
    fun switchTo(next: Long) {
        if (generation == next) return
        generation = next
        stops.reset()
        protection.reset()
        reserved.clear()
        failedWrites = 0
        events.clear()
        boundaries.clear()
        lost = 0
    }

    @Synchronized
    fun mark(remote: Boolean, name: String, fields: Map<String, Any?>): Boolean {
        // The protection observer must also see transitions which produce
        // their own event, especially STOPPING or STARTING -> STOPPED.
        val guard = if (generation != 0L) protection.observe(name, fields) else null
        val kind = DiagnosticEvent.fromMark(name, fields) ?: guard
        if (generation != 0L && remote && stops.unexpectedRestart(name, fields)) {
            offer(DiagnosticEvent.vpnUnexpectedRestart)
        }
        if (kind != null) offer(kind)
        return kind != null
    }

    @Synchronized
    fun offer(event: DiagnosticEvent, duration: Int = -1, at: Long = System.currentTimeMillis(), count: Int = 1) {
        if (generation == 0L) return
        if (events.size < 256) {
            events.add(Observation(event, at, duration, count))
        } else if (lost < Int.MAX_VALUE) {
            lost++
        }
        wake()
    }

    @Synchronized
    fun boundary(change: Boundary) {
        if (generation == 0L) return
        // Only begin can consume capacity. Each admitted task reserves its
        // final message until it is consumed, including across batch flushes.
        if (change.begin) {
            if (change.ticket in reserved || boundaries.any { it.ticket == change.ticket }) return
            if (boundaries.size + reserved.size > 510 || reserved.size >= 128) {
                if (lost < Int.MAX_VALUE) lost++
                wake()
                return
            }
            reserved.add(change.ticket)
        } else if (!reserved.remove(change.ticket)) {
            // Duplicate, stale or refused begin. Never create a new outcome
            // after the consent generation changed.
            return
        }
        boundaries.add(change)
        wake()
    }

    fun captureGeneration(): Long = generation

    @Synchronized
    fun recordNative(expected: Long, event: String) {
        if (expected == 0L || expected != generation) return
        val kind = when (event) {
            "providerAutoSuccess" -> DiagnosticEvent.providerAutoSuccess
            "providerAutoFailed" -> DiagnosticEvent.providerAutoFailed
            else -> return
        }
        offer(kind)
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
            Batch(generation, events.toList(), lost, boundaries.toList(), failedWrites).also {
                failedWrites = 0
                events.clear()
                // Leave the prefix charged against the 512-slot limit until
                // atomic replacement succeeds. Producers can append but never
                // displace earlier starts or uncommitted final outcomes.
                lost = 0
            }
        }
        try {
            append(batch)
            synchronized(this) {
                if (generation == batch.generation) boundaries.subList(0, batch.boundaries.size).clear()
            }
        } catch (_: Exception) {
            synchronized(this) {
                if (generation == batch.generation) {
                    failedWrites = (failedWrites.toLong() + batch.failedWrites + 1).coerceAtMost(Int.MAX_VALUE.toLong()).toInt()
                    // The next existing flush or read retries boundaries in
                    // order. Only non-retryable detail messages were lost.
                    lost = (lost.toLong() + batch.lost + batch.items.size).coerceAtMost(Int.MAX_VALUE.toLong()).toInt()
                }
            }
        }
    }

    @Synchronized
    fun pendingLosses(): Int = lost

    @Synchronized
    fun pendingRetry(): Batch? = if (failedWrites == 0) null else
        Batch(generation, emptyList(), 0, boundaries.toList(), failedWrites)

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

    private var writeGeneration = 0L
    private var previousWrite = -1
    val queue = DiagnosticQueue(schedule) { batch ->
        val start = System.nanoTime()
        val last = if (batch.generation == writeGeneration) previousWrite else -1
        disk.append(batch.copy(previousWrite = last, remote = remote), ::sample)
        writeGeneration = batch.generation
        previousWrite = durationBand((System.nanoTime() - start) / 1_000_000)
    }
    private val nextCheck = AtomicLong(0L)

    fun mark(name: String, fields: Map<String, Any?>) = queue.mark(remote, name, fields)

    fun refresh(coldStart: Boolean = false, missedSignal: Boolean = false, onDemand: Boolean = false) {
        val previous = queue.captureGeneration()
        val current = runCatching { disk.generation(newMainProcess = coldStart && !remote) }.getOrDefault(0L)
        queue.switchTo(current)
        if (!remote || current == 0L) return
        // No pre-consent mark is replayed. Only record that the first event
        // could not be verified because the update arrived late.
        if (previous != current && !coldStart) {
            nextSample = 0L
            if (missedSignal || onDemand) queue.offer(DiagnosticEvent.remoteCoverageGap, at = disk.timestamp())
            else queue.offer(DiagnosticEvent.remoteConfirmed, at = disk.timestamp())
        }
        if (onDemand) queue.flush()
    }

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
        val snapshot = disk.query(enabled, clear, retry = queue.pendingRetry(), history = history)
        queue.switchTo(snapshot.generation)
        if (clear || enabled == false) nextSample = 0L
        val missed = queue.pendingLosses()
        if (missed == 0) return snapshot.report
        val total = ((snapshot.report["lost"] as Int).toLong() + missed).coerceAtMost(Int.MAX_VALUE.toLong())
        return snapshot.report + ("lost" to total.toInt())
    }
}

internal fun remoteExit(event: DiagnosticEvent) = when (event) {
    DiagnosticEvent.exitCrash -> DiagnosticEvent.remoteExitCrash
    DiagnosticEvent.exitAnr -> DiagnosticEvent.remoteExitAnr
    DiagnosticEvent.exitLowMemory -> DiagnosticEvent.remoteExitLowMemory
    DiagnosticEvent.exitRequested -> DiagnosticEvent.remoteExitRequested
    else -> DiagnosticEvent.remoteExitUnknown
}

private val countedKinds = setOf(
    DiagnosticEvent.profileStreak, DiagnosticEvent.providerStreak,
    DiagnosticEvent.probeHealthAttempted, DiagnosticEvent.probeHealthValid, DiagnosticEvent.probeHealthPassed,
    DiagnosticEvent.probeGptAttempted, DiagnosticEvent.probeGptValid, DiagnosticEvent.probeGptPassed,
    DiagnosticEvent.probeYoutubeAttempted, DiagnosticEvent.probeYoutubeValid, DiagnosticEvent.probeYoutubePassed,
)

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
                val onDemand = intent?.getBooleanExtra("read", false) == true
                worker.execute { session.refresh(onDemand = onDemand) }
            }
        }
        ContextCompat.registerReceiver(app, receiver, IntentFilter(action(app)), ContextCompat.RECEIVER_NOT_EXPORTED)
    }

    internal fun mark(name: String, fields: Map<String, Any?>) {
        val session = runtime ?: return
        if (session.mark(name, fields) && session.shouldRefresh(SystemClock.elapsedRealtime())) {
            worker.execute { session.refresh(missedSignal = true) }
        }
    }

    /** Observation only. No logging, exception propagation or service calls. */
    fun signal(name: String, result: Boolean? = null) {
        runCatching { mark(name, if (result == null) emptyMap() else mapOf("result" to result)) }
    }

    fun captureGeneration(): Long = runtime?.queue?.captureGeneration() ?: 0L

    fun recordNative(generation: Long, event: String) {
        runtime?.queue?.recordNative(generation, event)
    }

    fun boundary(operation: String, ticket: Long, begin: Boolean, event: String? = null, durationMs: Long? = null) {
        if (ticket <= 0 || operation.length > 16) return
        val action = Operation.entries.singleOrNull { it.name == operation } ?: return
        val at = System.currentTimeMillis()
        val outcome = event?.let { Observation(DiagnosticEvent.fromDart(it) ?: return, at, durationBand(durationMs)) }
        runtime?.queue?.boundary(Boundary(Ticket(action, ticket), begin, at, outcome))
    }

    fun record(event: String, durationMs: Long?, count: Long = 1) {
        val pending = runtime?.queue ?: return
        val kind = DiagnosticEvent.fromDart(event) ?: return
        if (count !in 1L..1_000_000L || count != 1L && kind !in countedKinds) return
        pending.offer(kind, durationBand(durationMs), count = count.toInt())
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
                if (clear || enabled != null || report["enabled"] == true) {
                    // Only an already-running remote receiver can answer.
                    // Do not bind, wake a service or block this snapshot.
                    runCatching {
                        app.sendBroadcast(Intent(action(app)).setPackage(app.packageName)
                            .putExtra("read", !clear && enabled == null))
                    }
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
        var latestCrash: ApplicationExitInfo? = null
        val observations = am.getHistoricalProcessExitReasons(pkg, 0, 64).mapNotNull { info ->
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
            if ((kind == DiagnosticEvent.exitCrash || kind == DiagnosticEvent.exitAnr) &&
                (latestCrash == null || info.timestamp > latestCrash!!.timestamp)
            ) {
                latestCrash = info
            }
            Observation(if (info.processName == pkg) kind else remoteExit(kind), info.timestamp)
        }
        latestCrash?.let { info ->
            runCatching {
                val trace = info.traceInputStream?.use { stream ->
                    val buf = ByteArray(1024)
                    var total = 0
                    while (total < buf.size) {
                        val n = stream.read(buf, total, buf.size - total)
                        if (n <= 0) break
                        total += n
                    }
                    if (total > 0) String(buf, 0, total, Charsets.UTF_8) else ""
                }.orEmpty()
                val summary = "timestamp=${info.timestamp}\nreason=${info.reason}\nprocess=${info.processName}\n" +
                    "description=${info.description.orEmpty()}\n" +
                    if (trace.isNotEmpty()) "trace:\n$trace\n" else ""
                File(app.noBackupFilesDir, "beta-last-crash.txt").writeText(summary)
            }
        }
        return observations
    }
}
