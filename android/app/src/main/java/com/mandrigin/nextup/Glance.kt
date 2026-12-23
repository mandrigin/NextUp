package com.mandrigin.nextup

import java.time.Instant
import kotlin.math.pow
import kotlin.math.roundToInt

val Range.gapHeight: Int get() = 48 + (84 * ((minutes-15)/165.0).coerceIn(0.0,1.0).pow(.72)).roundToInt()
val Range.gapRows: Int get() = 2 + (16 * (minutes/180.0).coerceIn(0.0,1.0)).roundToInt()

data class Glance(val meeting: Meeting?, val live: Boolean, val gap: Range?, val adjacent: Boolean,
                  val horizon: Range, val blocks: List<Block>, val nextUpdate: Long)

/** Use visible calls for the display. Independently validate a gap against *all* selected busy data. */
fun glance(snapshot: Snapshot, hidden: Set<String>, now: Long): Glance {
    val days = agenda(snapshot, hidden, now)
    val blocks = days.flatMap { it.blocks }
    val first = blocks.firstOrNull()
    val meeting = first?.cards?.first()?.meeting
    // Include a useful slice of the agenda even when the next call is tomorrow.
    val hour = Instant.ofEpochMilli(now).atZone(snapshot.zone).withMinute(0).withSecond(0).withNano(0)
        .toInstant().toEpochMilli()
    val reference = if (meeting != null && meeting.start >= hour + 180 * MINUTE) meeting.start else now
    val start = Instant.ofEpochMilli(reference).atZone(snapshot.zone).withMinute(0).withSecond(0).withNano(0)
        .toInstant().toEpochMilli()
    val horizon = Range(start, start + 180 * MINUTE)
    val live = meeting != null && meeting.start <= now
    val next = blocks.getOrNull(1)
    val adjacent = meeting != null && next != null && meeting.end == next.start
    val gap = if (meeting != null && next != null && meeting.end == first.end &&
        meeting.end < next.start && meeting.end.day(snapshot.zone) == next.start.day(snapshot.zone)) {
        val window = Range(meeting.end, next.start)
        window.takeIf { freeRanges(window, snapshot.meetings) == listOf(window) }
    } else null
    val transitions = blocks.flatMap { it.cards }.flatMap { listOf(it.range.start, it.range.end) }
    val change = (transitions + (hour + 60 * MINUTE)).filter { it > now }.min()
    return Glance(meeting, live, gap, adjacent, horizon, blocks.filter { it.start < horizon.end }, change)
}

// A normal non-waking alarm may be batched. Step closer to an event boundary in
// successively shorter intervals to reduce drift without needing exact-alarm access.
fun refreshAt(now: Long, change: Long): Long {
    val remaining = change - now
    return if (remaining <= MINUTE) change else now + remaining / 2
}
