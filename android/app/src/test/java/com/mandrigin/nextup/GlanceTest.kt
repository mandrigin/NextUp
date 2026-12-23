package com.mandrigin.nextup

import org.junit.Assert.*
import org.junit.Test
import java.time.LocalDate
import java.time.ZoneId

class GlanceTest {
    private val zone = ZoneId.of("Europe/Zurich")
    private val start = LocalDate.of(2026, 12, 23).at(9, zone)
    private val source = Source(1, "Studio", "Sample", 0)
    private fun call(s: Int, e: Int, title: String = "Standup") =
        Meeting(s.toLong(), source, title, start + s * MINUTE, start + e * MINUTE)
    private fun view(vararg meetings: Meeting, at: Int = 12, hidden: Set<String> = emptySet()) =
        glance(Snapshot(listOf(source), meetings.toList(), start, zone), hidden, start + at * MINUTE)

    @Test fun breakSizesAreDistinctAndCapped() {
        val gaps = listOf(10, 50, 180).map { Range(0, it * MINUTE) }
        assertEquals(listOf(48, 76, 132), gaps.map { it.gapHeight })
        assertEquals(listOf(3, 6, 18), gaps.map { it.gapRows })
        assertEquals(132, Range(0, 900 * MINUTE).gapHeight)
    }

    @Test fun refreshDeadlineNeverOutlivesBoundary() {
        for (i in 1..3600) {
            val end = start + i * 1000L
            assertTrue(refreshAt(start, end) in start+1..end)
        }
    }

    @Test fun callChangesFromUpcomingToLiveAndDisappearsOnEnd() {
        val first = call(30,60)
        val later = call(90,120)
        val upcoming = view(first, later)
        assertFalse(upcoming.live)
        assertEquals(first.start, upcoming.nextUpdate)
        assertEquals(Range(first.end, later.start), upcoming.gap)
        val live = view(first, later, at = 30)
        assertTrue(live.live)
        assertEquals(first.end, live.nextUpdate)
        assertEquals(later, view(first, later, at = 60).meeting)
        assertNull(view(first, later, at = 120).meeting)
    }

    @Test fun busyHiddenTimeDoesNotBecomeAFreeGap() {
        val result = view(call(30,60),call(70,80,"Hidden"),call(90,120),hidden = setOf("hidden"))
        assertNull(result.gap)
        assertEquals(2, result.blocks.size)
        assertNull(view(call(30,60), call(90,120), call(-300,700).copy(allDay = true)).gap)
    }

    @Test fun adjacentAndOverlappingAreNotBreaks() {
        assertTrue(view(call(30,60), call(60,90)).adjacent)
        val overlaps = view(call(30,60),call(50,90),call(100,120))
        assertEquals(2, overlaps.blocks.first().columns)
        assertNull(overlaps.gap)
    }

    @Test fun futureStripShowsTheNextDayWhenTodayIsClear() {
        val next = call(1460,1490)
        val result = view(next)
        assertEquals(next, result.meeting)
        assertTrue(next.start in result.horizon.start until result.horizon.end)
        assertEquals(180, result.horizon.minutes)
        assertNull(view(call(840,870), next).gap) // 23:00 today to 09:20 tomorrow
        assertEquals(50L, view(call(1380,1410), next).gap?.minutes)
    }
}
