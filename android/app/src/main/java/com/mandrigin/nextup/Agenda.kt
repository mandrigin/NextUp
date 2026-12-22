package com.mandrigin.nextup

import java.time.*
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.max

const val MINUTE = 60_000L
val clockFormat: DateTimeFormatter = DateTimeFormatter.ofPattern("HH:mm")
fun Long.time(zone: ZoneId): String = Instant.ofEpochMilli(this).atZone(zone).format(clockFormat)
fun Long.day(zone: ZoneId): LocalDate = Instant.ofEpochMilli(this).atZone(zone).toLocalDate()
fun LocalDate.at(hour: Int, zone: ZoneId) = atStartOfDay().plusHours(hour.toLong()).atZone(zone).toInstant().toEpochMilli()
fun LocalDate.label(today: LocalDate): String = when (this) {
    today -> "Today"
    today.plusDays(1) -> "Tomorrow"
    else -> format(DateTimeFormatter.ofPattern("EEEE", Locale.ENGLISH))
}
fun duration(minutes: Long): String = when {
    minutes < 60 -> "${minutes} min"
    minutes % 60 == 0L -> "${minutes / 60}h"
    else -> "${minutes / 60}h ${minutes % 60}m"
}
private val spaces = Regex("\\s+")
fun String.titleKey() = trim().replace(spaces, " ").lowercase(Locale.ROOT)

data class Source(val id: Long, val name: String, val account: String, val color: Int)

data class Meeting(
    val id: Long,
    val source: Source,
    val title: String,
    val start: Long,
    val end: Long,
    val allDay: Boolean = false,
    val needsReply: Boolean = false,
    val tentative: Boolean = false,
    val invitation: Boolean = false,
    val link: String? = null,
    val busy: Boolean = true
)

data class Snapshot(
    val sources: List<Source>,
    val meetings: List<Meeting>,
    val loadedAt: Long,
    val zone: ZoneId,
    val enabled: Set<Long> = sources.map { it.id }.toSet()
)

data class Range(val start: Long, val end: Long) {
    val minutes get() = (end - start) / MINUTE
    fun label(zone: ZoneId) = "${start.time(zone)} – ${end.time(zone)}"
}

data class Card(val meeting: Meeting, val range: Range, val column: Int = 0, val span: Int = 1)
data class Block(val cards: List<Card>, val columns: Int, val conflicts: List<Range>) {
    val start = cards.first().range.start
    val end = cards.maxOf { it.range.end }
}
data class AgendaDay(val date: LocalDate, val blocks: List<Block>) {
    val count = blocks.sumOf { it.cards.size }
}

// Endpoints that touch are back-to-back. Only strictly overlapping ranges share a block.
fun agenda(snapshot: Snapshot, hidden: Set<String>, now: Long): List<AgendaDay> {
    val zone = snapshot.zone
    val visible = snapshot.meetings.filter {
        it.end > now && !it.allDay && it.title.titleKey() !in hidden
    }
    return List(7) { index ->
        val date = now.day(zone).plusDays(index.toLong())
        val start = date.at(0, zone)
        val end = date.plusDays(1).at(0, zone)
        val cards = visible.mapNotNull {
            val clipped = Range(maxOf(start, it.start), minOf(end, it.end))
            if (clipped.start < clipped.end) Card(it, clipped) else null
        }.sortedWith(compareBy<Card> { it.range.start }.thenByDescending { it.range.end })
        val groups = mutableListOf<MutableList<Card>>()
        var lastEnd = Long.MIN_VALUE
        for (card in cards) {
            if (card.range.start >= lastEnd) groups.add(mutableListOf())
            groups.last().add(card)
            lastEnd = max(lastEnd, card.range.end)
        }
        AgendaDay(date, groups.map(::layout))
    }
}

private fun layout(cards: List<Card>): Block {
    val ends = mutableListOf<Long>()
    val placed = cards.map { card ->
        val lane = ends.indexOfFirst { it <= card.range.start }.let { if (it < 0) ends.size else it }
        if (lane == ends.size) ends.add(card.range.end) else ends[lane] = card.range.end
        card.copy(column = lane)
    }
    val expanded = placed.map { card ->
        val next = placed.filter {
            it.column > card.column && it.range.end > card.range.start && it.range.start < card.range.end
        }.minOfOrNull { it.column } ?: ends.size
        card.copy(span = next - card.column)
    }
    val points = cards.flatMap { listOf(it.range.start, it.range.end) }.distinct().sorted()
    val conflicts = mutableListOf<Range>()
    for ((a, b) in points.zipWithNext()) {
        if (cards.count { it.range.start <= a && it.range.end >= b } >= 2) {
            if (conflicts.lastOrNull()?.end == a) conflicts[conflicts.lastIndex] = Range(conflicts.last().start, b)
            else conflicts.add(Range(a, b))
        }
    }
    return Block(expanded, ends.size, conflicts)
}

// The same vertical coordinates drive the time rail, every card and the conflict stripe.
fun Block.axis(minHeight: Float): Map<Long, Float> {
    val points = cards.flatMap { listOf(it.range.start, it.range.end) }.distinct().sorted()
    val positions = mutableMapOf(start to 0f)
    val scale = (200f * MINUTE / (end - start)).coerceAtMost(2.4f)
    for ((a, b) in points.zipWithNext()) {
        val nominal = positions.getValue(a) + max(22f, (b - a) * scale / MINUTE)
        val floor = cards.filter { it.range.end == b }.maxOfOrNull { positions.getValue(it.range.start) + minHeight }
        positions[b] = max(nominal, floor ?: 0f)
    }
    return positions
}

enum class Period(val label: String, val from: Int, val until: Int) {
    DAY("Any time", 9, 17), AM("Morning", 9, 12), PM("Afternoon", 12, 17)
}

fun freeRanges(bounds: Range, events: List<Meeting>): List<Range> = buildList {
    var cursor = bounds.start
    for (event in events.sortedBy { it.start }) {
        if (!event.busy || event.end <= cursor) continue
        if (event.start >= bounds.end) break
        if (cursor < event.start) add(Range(cursor, event.start))
        cursor = max(cursor, event.end)
    }
    if (cursor < bounds.end) add(Range(cursor, bounds.end))
}

data class Suggestion(val slot: Range, val window: Range)

// Prefer ten minutes to reset on either side, outside lunch, then earlier openings.
// Offer alternatives across separate gaps before filling in a single large gap.
fun suggest(snapshot: Snapshot, date: LocalDate, length: Int, period: Period, now: Long,
            within: Range? = null): List<Suggestion> {
    if (length <= 0 || date.isBefore(now.day(snapshot.zone)) || date.isAfter(now.day(snapshot.zone).plusDays(6))) return emptyList()
    val bounds = within ?: Range(date.at(period.from, snapshot.zone), date.at(period.until, snapshot.zone))
    val free = freeRanges(bounds.copy(start = max(bounds.start, now)), snapshot.meetings)
    val lunchStart = date.at(12, snapshot.zone)
    val lunchEnd = date.at(13, snapshot.zone)
    val size = length * MINUTE
    val increment = 5 * MINUTE
    fun score(option: Suggestion): Long {
        val (slot, window) = option
        val before = (slot.start - window.start) / MINUTE
        val after = (window.end - slot.end) / MINUTE
        val lunch = slot.start < lunchEnd && slot.end > lunchStart
        return minOf(before, 10) + minOf(after, 10) + minOf(before, after, 10) -
            (if (lunch) 12 else 0) + (if ((slot.start / MINUTE) % 15 == 0L) 2 else 0)
    }
    val choices = free.flatMap { gap ->
        val first = ((gap.start + increment - 1) / increment) * increment
        (first..(gap.end - size) step increment).map { Suggestion(Range(it, it + size), gap) }
    }.sortedWith(compareByDescending<Suggestion> { score(it) }.thenBy { it.slot.start })
    val best = mutableListOf<Suggestion>()
    for (pick in choices.distinctBy { it.window } + choices) {
        if (best.none { pick.slot.start < it.slot.end && pick.slot.end > it.slot.start }) best.add(pick)
        if (best.size == 3) break
    }
    return best
}
