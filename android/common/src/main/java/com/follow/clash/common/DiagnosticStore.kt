package com.follow.clash.common

import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.File
import java.io.RandomAccessFile
import java.util.UUID
import java.util.zip.CRC32

internal const val HOUR = 3_600_000L
private const val MINUTE = 60_000L
private const val WEEK = 168 * HOUR
private const val MAX_OPEN = 128
private const val MAGIC = 0x53434405 // Bump this for incompatible binary or enum changes.
private const val MAX_BYTES = 490_000 // live + staging file together below 1 MB
// Worst case on disk: 34,000 * 13 bytes + 169 hours of interrupted
// tasks (up to 32 kinds) + losses, tickets, header and checksum < 490 kB.
// Pending tasks are a report-only gauge and never serialized.
internal const val MAX_ROWS = 34_000
private const val MAX_OPERATIONS = 32

internal data class Observation(
    val event: DiagnosticEvent,
    val at: Long,
    val duration: Int = -1, // Duration band or, for memory samples only, MiB band.
    val count: Int = 1,
)

// A ticket is a positive, per-engine random counter, never a profile or session ID.
@androidx.annotation.Keep
internal enum class Operation {
    ip, profile, selection, config, backup, restore, provider, resource, probe,
    providerRefresh, providerImport, settings, backupSave, backupUpload, restoreRead, restoreDownload,
    healthProbe, gptProbe, youtubeProbe,
}
internal data class Ticket(val operation: Operation, val number: Long)
internal data class Boundary(
    val ticket: Ticket,
    val begin: Boolean,
    val at: Long,
    val result: Observation? = null,
)
internal data class Batch(
    val generation: Long,
    val items: List<Observation>,
    val lost: Int,
    val boundaries: List<Boundary> = emptyList(),
    val failedWrites: Int = 0,
    val previousWrite: Int? = null,
    val remote: Boolean = false,
)

private data class Bucket(val hour: Long, val event: DiagnosticEvent)
private class TaskStats(var count: Int = 0, var max: Int = -1)
private class Stats(var first: Long, var last: Long, var count: Int, var max: Int) {
    var tasks: MutableMap<Operation, TaskStats>? = null
}

private fun Int.plusCount(n: Int) = (toLong() + n).coerceAtMost(Int.MAX_VALUE.toLong()).toInt()

/** A new random generation on every opt-in and clear invalidates queued
 * writes from both processes, even if the wall clock has moved backwards. */
private class Ledger(val generation: Long, val since: Long) {
    val rows = mutableMapOf<Bucket, Stats>()
    val losses = mutableMapOf<Long, Int>()
    val open = mutableMapOf<Ticket, Long>()

    fun boundary(change: Boundary, now: Long) {
        if (!change.begin) {
            open.remove(change.ticket)
            change.result?.let { add(it, now) }
        } else if (change.at in since..now && change.ticket !in open) {
            if (open.size == MAX_OPEN) drop(now, 1)
            else open[change.ticket] = change.at / MINUTE * MINUTE
        }
    }

    fun retain(now: Long): Boolean {
        // Drop a boundary hour conservatively so no retained sample exceeds seven days.
        val removed = rows.keys.removeAll { it.hour < now - WEEK || it.hour > now }
        val expired = open.values.removeAll { it < now - WEEK || it > now }
        return losses.keys.removeAll { it < now - WEEK || it > now } || removed || expired
    }

    fun drop(now: Long, count: Int) {
        val hour = now / HOUR * HOUR
        losses[hour] = (losses[hour] ?: 0).plusCount(count)
    }

    // If a future schema ever outgrows the current weekly budget, free an
    // entire oldest hour before encoding. Preserve today and disclose losses.
    private fun trim(now: Long) {
        val oldest = rows.keys.minOf { it.hour }
        val iterator = rows.entries.iterator()
        while (iterator.hasNext()) {
            val entry = iterator.next()
            if (entry.key.hour == oldest) {
                drop(now, entry.value.count)
                iterator.remove()
            }
        }
    }

    fun add(item: Observation, now: Long, operation: Operation? = null) {
        val hour = item.at / HOUR * HOUR
        if (item.at !in since..now || hour < now - WEEK) return
        val minute = item.at / MINUTE * MINUTE
        val key = Bucket(hour, item.event)
        if (rows.size >= MAX_ROWS && key !in rows) trim(now)
        val row = rows.getOrPut(key) { Stats(minute, minute, 0, -1) }
        row.first = minOf(row.first, minute)
        row.last = maxOf(row.last, minute)
        row.max = maxOf(row.max, item.duration)
        row.count = when (item.event) {
            DiagnosticEvent.profileStreak, DiagnosticEvent.providerStreak -> maxOf(row.count, item.count)
            else -> row.count.plusCount(item.count)
        }
        if (operation != null) {
            val tasks = row.tasks ?: mutableMapOf<Operation, TaskStats>().also { row.tasks = it }
            val task = tasks.getOrPut(operation) { TaskStats() }
            task.count = task.count.plusCount(1)
            task.max = maxOf(task.max, item.duration)
        }
    }

    fun report() = rows.map { (key, value) ->
        buildMap<String, Any> {
            put("event", key.event.name)
            put("hourMs", key.hour)
            put("count", value.count)
            put("firstMs", value.first)
            put("lastMs", value.last)
            put("maxMs", if (key.event.memory) -1 else value.max)
            if (key.event.memory) put("peakMb", value.max)
            value.tasks?.let { tasks ->
                put("tasks", tasks.mapKeys { it.key.name }.mapValues {
                    mapOf("count" to it.value.count, "maxMs" to it.value.max)
                })
            }
        }
    }

    fun encode(build: Int, installed: Long): ByteArray {
        check(rows.size <= MAX_ROWS && losses.size <= 169 && Operation.entries.size <= MAX_OPERATIONS)
        val bytes = ByteArrayOutputStream()
        DataOutputStream(bytes).use { out ->
            out.writeInt(MAGIC)
            out.writeInt(build)
            out.writeLong(installed)
            out.writeLong(generation)
            out.writeLong(since)
            out.writeInt(rows.size)
            rows.forEach { (key, value) ->
                out.writeInt((key.hour / HOUR).toInt())
                out.writeShort(key.event.ordinal)
                out.writeByte(((value.first - key.hour) / MINUTE).toInt())
                out.writeByte(((value.last - key.hour) / MINUTE).toInt())
                out.writeInt(value.count)
                // A row stores a band, never an arbitrary measurement.
                val bands = if (key.event.memory) memoryBands else durationBands
                out.writeByte(when (value.max) {
                    -1 -> 0
                    Int.MAX_VALUE -> 255
                    else -> 1 + bands.indexOf(value.max).also { check(it >= 0) }
                })
                if (key.event == DiagnosticEvent.operationInterrupted) {
                    val tasks = value.tasks.orEmpty()
                    out.writeByte(tasks.size)
                    tasks.forEach { (op, task) ->
                        out.writeByte(op.ordinal)
                        out.writeInt(task.count)
                    }
                }
            }
            out.writeInt(losses.size)
            losses.forEach { (hour, count) -> out.writeLong(hour); out.writeInt(count) }
            out.writeInt(open.size)
            open.forEach { (ticket, start) ->
                out.writeByte(ticket.operation.ordinal)
                out.writeLong(ticket.number)
                out.writeLong(start)
            }
            out.writeLong(CRC32().apply { update(bytes.toByteArray()) }.value)
        }
        check(bytes.size() <= MAX_BYTES)
        return bytes.toByteArray()
    }

    companion object {
        fun decode(data: ByteArray, build: Int, installed: Long): Ledger? {
            require(data.size in 48..MAX_BYTES)
            val reader = DataInputStream(ByteArrayInputStream(data))
            if (reader.readInt() != MAGIC || reader.readInt() != build || reader.readLong() != installed) return null
            val ledger = Ledger(reader.readLong(), reader.readLong())
            require(ledger.generation != 0L && ledger.since >= installed)
            repeat(reader.readInt().also { require(it in 0..MAX_ROWS) }) {
                val hour = reader.readInt() * HOUR
                val key = Bucket(hour, DiagnosticEvent.entries[reader.readUnsignedShort()])
                val row = Stats(hour + reader.readUnsignedByte() * MINUTE,
                    hour + reader.readUnsignedByte() * MINUTE, reader.readInt(),
                    when (val band = reader.readUnsignedByte()) {
                        0 -> -1
                        255 -> Int.MAX_VALUE
                        else -> (if (key.event.memory) memoryBands else durationBands)[band - 1]
                    })
                if (key.event == DiagnosticEvent.operationInterrupted) {
                    val tasks = mutableMapOf<Operation, TaskStats>()
                    repeat(reader.readUnsignedByte().also { require(it <= MAX_OPERATIONS) }) {
                        val operation = Operation.entries[reader.readUnsignedByte()]
                        require(operation !in tasks)
                        tasks[operation] = TaskStats(reader.readInt().also { require(it > 0) })
                    }
                    if (tasks.isNotEmpty()) row.tasks = tasks
                }
                require(hour >= 0 && hour % HOUR == 0L && row.first in hour..row.last && row.last < hour + HOUR)
                require(row.count > 0)
                if (key.event.memory) require(row.max == Int.MAX_VALUE || row.max in memoryBands)
                else require(row.max == -1 || row.max == Int.MAX_VALUE || row.max in durationBands)
                ledger.rows[key] = row
            }
            repeat(reader.readInt().also { require(it in 0..169) }) {
                val hour = reader.readLong()
                val count = reader.readInt()
                require(hour >= 0 && hour % HOUR == 0L && count > 0)
                ledger.losses[hour] = count
            }
            repeat(reader.readInt().also { require(it in 0..MAX_OPEN) }) {
                val ticket = Ticket(Operation.entries[reader.readUnsignedByte()], reader.readLong())
                val start = reader.readLong()
                require(ticket.number > 0 && start >= 0 && start % MINUTE == 0L)
                ledger.open[ticket] = start
            }
            val checksum = CRC32().apply { update(data, 0, data.size - 8) }.value
            require(reader.readLong() == checksum && reader.available() == 0)
            return ledger
        }
    }
}

internal data class StoreState(val generation: Long, val report: Map<String, Any>)

/** Sole owner of a noBackupFilesDir subdirectory. The lock file is never
 * replaced; both processes re-read the live ledger inside its exclusive lock. */
internal class DiagnosticStore(
    private val dir: File,
    private val version: String,
    private val build: Int,
    private val installed: Long,
    private val replace: (File, File) -> Unit,
    private val now: () -> Long = System::currentTimeMillis,
) {
    fun timestamp(): Long = now()
    private val live = File(dir, "summary")
    private val temp = File(dir, "pending")
    // Exact start times are needed only in a live main process for the one-minute threshold.
    private val active = mutableMapOf<Ticket, Long>()

    private fun <T> locked(block: () -> T): T = synchronized(mutex) {
        check(dir.isDirectory || dir.mkdirs())
        RandomAccessFile(File(dir, "lock"), "rw").use {
            it.channel.lock().use {
                check(!temp.exists() || temp.delete())
                block()
            }
        }
    }

    private fun load(): Ledger? {
        if (!live.exists()) return null
        require(live.length() <= MAX_BYTES)
        val saved = Ledger.decode(live.readBytes(), build, installed)
        if (saved == null) check(live.delete())
        return saved
    }

    private fun save(ledger: Ledger) {
        val data = ledger.encode(build, installed)
        try {
            temp.outputStream().use { it.write(data); it.fd.sync() }
            replace(temp, live)
        } finally {
            temp.delete()
        }
    }

    fun purge() {
        if (dir.exists()) locked { check(!live.exists() || live.delete()) }
    }

    fun generation(newMainProcess: Boolean = false): Long = if (!dir.exists()) 0L else locked {
        val ledger = load() ?: return@locked 0L
        val timestamp = now()
        val expired = ledger.retain(timestamp)
        if (newMainProcess && ledger.open.isNotEmpty()) {
            // A new main process cannot attest to the previous operation's result.
            for ((ticket, start) in ledger.open) {
                ledger.add(Observation(DiagnosticEvent.operationInterrupted, maxOf(start, ledger.since)),
                    timestamp, ticket.operation)
            }
            ledger.open.clear()
            save(ledger)
        } else if (expired) {
            save(ledger)
        }
        ledger.generation
    }

    fun append(batch: Batch, sample: ((Long) -> Observation?)? = null) = locked {
        val ledger = load() ?: return@locked
        if (batch.generation != ledger.generation) return@locked
        val timestamp = now()
        ledger.retain(timestamp)
        if (batch.lost > 0) ledger.drop(timestamp, batch.lost)
        for (item in batch.items) ledger.add(item, timestamp)
        if (batch.failedWrites > 0) {
            ledger.add(Observation(DiagnosticEvent.diagnosticWriteFailed, timestamp, count = batch.failedWrites), timestamp)
        }
        if (batch.remote && batch.items.none { it.event == DiagnosticEvent.remoteConfirmed }) {
            ledger.add(Observation(DiagnosticEvent.remoteConfirmed, timestamp), timestamp)
        }
        if (batch.previousWrite != null) {
            ledger.add(Observation(DiagnosticEvent.diagnosticWrite, timestamp, batch.previousWrite), timestamp)
            val first = minOf(batch.items.minOfOrNull { it.at } ?: timestamp,
                batch.boundaries.minOfOrNull { it.at } ?: timestamp)
            if (first in ledger.since..timestamp) {
                ledger.add(Observation(DiagnosticEvent.diagnosticQueue, timestamp, durationBand(timestamp - first)), timestamp)
            }
        }
        // Consent has been checked under the interprocess lock before sampling.
        if (sample != null && (batch.items.isNotEmpty() || batch.boundaries.isNotEmpty())) {
            runCatching { sample(timestamp) }.getOrNull()?.let { ledger.add(it, timestamp) }
        }
        for (change in batch.boundaries) ledger.boundary(change, timestamp)
        save(ledger)
        active.keys.retainAll(ledger.open.keys)
        for (change in batch.boundaries) {
            if (change.begin && change.ticket in ledger.open) active.putIfAbsent(change.ticket, change.at)
        }
    }

    // Exit records are merged at report time only. Repeated reads cannot
    // re-count a system event, and no system history is copied to the ledger.
    fun query(
        enable: Boolean? = null,
        clear: Boolean = false,
        retry: Batch? = null,
        history: (() -> List<Observation>?)? = null,
    ): StoreState {
        if (enable != true && !dir.exists()) return report(null, now(), null)
        return locked { update(enable, clear, retry, history) }
    }

    private fun update(
        enable: Boolean?,
        clear: Boolean,
        retry: Batch?,
        history: (() -> List<Observation>?)?,
    ): StoreState {
        val timestamp = now()
        var ledger = if (enable == false) {
            check(!live.exists() || live.delete())
            null
        } else {
            load()
        }
        if (ledger == null && enable == true || ledger != null && clear) {
            check(timestamp >= installed)
            ledger = Ledger(UUID.randomUUID().leastSignificantBits, timestamp)
            save(ledger)
        } else if (ledger?.retain(timestamp) == true) {
            save(ledger)
        }
        if (clear || ledger == null) active.clear()
        val exits = if (ledger != null) runCatching { history?.invoke() }.getOrNull() else null
        if (ledger != null) {
            // A read while writes still fail must not show a finished task
            // as hung. Overlay only this generation's uncommitted state in
            // the read-only snapshot, never persist it via a second path.
            if (retry != null && retry.generation == ledger.generation) {
                ledger.add(Observation(DiagnosticEvent.diagnosticWriteFailed, timestamp, count = retry.failedWrites), timestamp)
                for (change in retry.boundaries) ledger.boundary(change, timestamp)
            }
            for (item in exits.orEmpty()) if (item.at > ledger.since) ledger.add(item, timestamp)
            for ((ticket, start) in ledger.open) {
                val began = active[ticket] ?: (start + MINUTE - 1)
                if (timestamp - began > MINUTE) {
                    ledger.add(Observation(DiagnosticEvent.operationPending, timestamp, durationBand(timestamp - began)),
                        timestamp, ticket.operation)
                }
            }
        }
        return report(ledger, timestamp, exits)
    }

    private fun report(ledger: Ledger?, timestamp: Long, exits: List<Observation>?): StoreState =
        StoreState(
            ledger?.generation ?: 0L,
            mapOf(
                "enabled" to (ledger != null), "version" to version, "build" to build,
                "sinceMs" to (ledger?.since ?: 0L), "nowMs" to timestamp,
                "lost" to (ledger?.losses?.values?.fold(0) { total, n -> total.plusCount(n) } ?: 0),
                "rows" to ledger?.report().orEmpty(), "exitHistoryAvailable" to (exits != null),
            ),
        )

    companion object {
        private val mutex = Any()
    }
}
