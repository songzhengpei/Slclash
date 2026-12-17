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
private const val MAGIC = 0x53434403 // Bump this for incompatible binary or enum changes.
private const val MAX_BYTES = 490_000 // live + staging file together below 1 MB
private const val MAX_ROWS = 12_000

internal data class Observation(
    val event: DiagnosticEvent,
    val at: Long,
    val duration: Int = -1, // Duration band or, for memory samples only, MiB band.
)

// A ticket is a positive, per-engine random counter, never a profile or session ID.
@androidx.annotation.Keep
internal enum class Operation { ip, profile, selection, config, backup, restore, provider, resource, probe }
internal data class Ticket(val operation: Operation, val number: Long)
internal data class Boundary(val ticket: Ticket, val begin: Boolean, val at: Long)
internal data class Batch(
    val generation: Long,
    val items: List<Observation>,
    val lost: Int,
    val boundaries: List<Boundary> = emptyList(),
)

private data class Bucket(val hour: Long, val event: DiagnosticEvent)
private class Stats(var first: Long, var last: Long, var count: Int, var max: Int)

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

    fun add(item: Observation, now: Long) {
        val hour = item.at / HOUR * HOUR
        if (item.at !in since..now || hour < now - WEEK) return
        val minute = item.at / MINUTE * MINUTE
        val row = rows.getOrPut(Bucket(hour, item.event)) { Stats(minute, minute, 0, -1) }
        row.first = minOf(row.first, minute)
        row.last = maxOf(row.last, minute)
        row.max = maxOf(row.max, item.duration)
        row.count = row.count.plusCount(1)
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
        }
    }

    fun encode(build: Int, installed: Long): ByteArray {
        check(rows.size <= MAX_ROWS && losses.size <= 169)
        val bytes = ByteArrayOutputStream()
        DataOutputStream(bytes).use { out ->
            out.writeInt(MAGIC)
            out.writeInt(build)
            out.writeLong(installed)
            out.writeLong(generation)
            out.writeLong(since)
            out.writeInt(rows.size)
            rows.forEach { (key, value) ->
                out.writeLong(key.hour)
                out.writeShort(key.event.ordinal)
                out.writeLong(value.first)
                out.writeLong(value.last)
                out.writeInt(value.count)
                out.writeInt(value.max)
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
                val hour = reader.readLong()
                val key = Bucket(hour, DiagnosticEvent.entries[reader.readUnsignedShort()])
                val row = Stats(reader.readLong(), reader.readLong(), reader.readInt(), reader.readInt())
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
            for (start in ledger.open.values) {
                ledger.add(Observation(DiagnosticEvent.operationInterrupted, maxOf(start, ledger.since)), timestamp)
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
        history: (() -> List<Observation>?)? = null,
    ): StoreState {
        if (enable != true && !dir.exists()) return report(null, now(), null)
        return locked { update(enable, clear, history) }
    }

    private fun update(
        enable: Boolean?,
        clear: Boolean,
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
            for (item in exits.orEmpty()) if (item.at > ledger.since) ledger.add(item, timestamp)
            for ((ticket, start) in ledger.open) {
                val began = active[ticket] ?: (start + MINUTE - 1)
                if (timestamp - began > MINUTE) {
                    ledger.add(Observation(DiagnosticEvent.operationPending, timestamp), timestamp)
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
