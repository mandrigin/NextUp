package com.mandrigin.nextup

import org.junit.Assert.*
import org.junit.Test
import java.time.*
import kotlin.random.Random

class AgendaTest {
    private val zone = ZoneId.of("Europe/Zurich")
    private val day = LocalDate.of(2026, 3, 27)
    private val now = day.at(8, zone)
    private val calendar = Source(1, "Example", "person@example.com", 0)
    private fun at(hour: Int, minute: Int = 0) = day.at(hour, zone) + minute * MINUTE
    private fun call(start: Long, end: Long, name: String = "Standup") =
        Meeting(start, calendar, name, start, end)
    private fun phone(vararg events: Meeting) = Snapshot(listOf(calendar), events.toList(), now, zone)
    private fun blocks(vararg events: Meeting) = agenda(phone(*events), emptySet(), now).first().blocks

    @Test fun sevenLocalDaysAcrossClockChange() {
        val days = agenda(phone(), emptySet(), now)
        assertEquals(7, days.size)
        assertEquals(day.plusDays(6), days.last().date)
        assertEquals(23, (days[3].date.at(0, zone) - days[2].date.at(0, zone)) / MINUTE / 60)
        assertTrue(days.all { it.blocks.isEmpty() })
    }

    @Test fun touchingEventsAreSeparateAndHaveNoGap() {
        val a = call(at(10), at(11))
        val b = call(at(11), at(12))
        val list = blocks(b, a)
        assertEquals(2, list.size)
        assertEquals(list.first().end, list.last().start)
        assertTrue(freeRanges(Range(at(10), at(12)), listOf(a,b)).isEmpty())
    }

    @Test fun tripleConflictCountsMinutesOnceAndReusesLanes() {
        val group = blocks(call(at(10),at(12)), call(at(10,15),at(11)),
            call(at(10,30),at(10,45)), call(at(11),at(11,10))).single()
        assertEquals(3, group.columns)
        assertEquals(listOf(Range(at(10,15), at(11,10))), group.conflicts)
        assertEquals(2, group.cards.last().span)
        assertEquals(1, group.cards.last().column)
    }

    @Test fun splitConflictNeverMarksClearMinutes() {
        val group = blocks(call(at(9), at(11)), call(at(9,10), at(9,20)), call(at(10,5), at(10,10))).single()
        assertEquals(listOf(Range(at(9,10),at(9,20)), Range(at(10,5),at(10,10))), group.conflicts)
        val y = group.axis(108f)
        assertTrue(group.cards.all { y.getValue(it.range.end) - y.getValue(it.range.start) >= 108f })
    }

    @Test fun overnightCardClipsToLocalDayButPreservesOccurrence() {
        val event = call(at(23), day.plusDays(1).at(1,zone))
        val days = agenda(phone(event), emptySet(), now)
        assertEquals(1, days[0].count)
        assertEquals(1, days[1].count)
        assertEquals(days[0].blocks.single().end, days[1].blocks.single().start)
        assertEquals(event, days[1].blocks.single().cards.single().meeting)
    }

    @Test fun hiddenAndAllDayRemainBusy() {
        val hidden = call(at(9), at(12), " Daycare   Duties ")
        val calendar = phone(hidden)
        assertTrue(agenda(calendar, setOf("daycare duties"), now).all { it.count == 0 })
        assertTrue(suggest(calendar, day, 20, Period.AM, now).isEmpty())
        val holiday = phone(call(day.at(0,zone), day.plusDays(1).at(0,zone)).copy(allDay = true))
        assertTrue(agenda(holiday, emptySet(), now).all { it.count == 0 })
        assertTrue(suggest(holiday, day, 20, Period.DAY, now).isEmpty())
    }

    @Test fun noPastOrOutOfRangeSuggestions() {
        assertTrue(suggest(phone(), day, 20, Period.DAY, at(16,44)).isEmpty())
        assertTrue(suggest(phone(), day.plusDays(7), 20, Period.DAY, now).isEmpty())
        assertTrue(suggest(phone(), day.minusDays(1), 20, Period.DAY, now).isEmpty())
        assertTrue(suggest(phone(), day, 0, Period.AM, now).isEmpty())
        assertTrue(suggest(phone(), day, 20, Period.AM, at(9,28)).all { it.slot.start >= at(9,30) })
    }

    @Test fun shortGapOffersExactFit() {
        val gap = Range(at(14,15), at(14,35))
        assertEquals(gap, suggest(phone(), day, 20, Period.DAY, now, gap).single().slot)
        assertTrue(suggest(phone(), day, 30, Period.DAY, now, gap).isEmpty())
    }

    @Test fun prefersBreaksAndAvoidsLunch() {
        val open = suggest(phone(), day, 20, Period.PM, now)
        assertEquals(3, open.size)
        assertEquals(at(13), open.first().slot.start)
        val morning = suggest(phone(), day, 20, Period.AM, now)
        assertEquals(at(9,15), morning.first().slot.start)
    }

    @Test fun clippedFreeAndNestedRanges() {
        val events = listOf(call(at(8),at(10)), call(at(9),at(9,30)), call(at(11),at(18)),
            call(at(10),at(11)).copy(busy = false))
        assertEquals(listOf(Range(at(10),at(11))), freeRanges(Range(at(9),at(17)), events))
    }

    @Test fun packedSchedulesHaveNoCollisions() {
        val rng = Random(23)
        repeat(100) {
            val meetings = List(12) {
                val start = at(9) + rng.nextInt(480) * MINUTE
                call(start, start + rng.nextInt(1, 80) * MINUTE)
            }
            val result = suggest(phone(*meetings.toTypedArray()), day, 15, Period.DAY, now)
            assertTrue(result.size <= 3)
            for ((i, option) in result.withIndex()) {
                val t = option.slot
                assertEquals(15, t.minutes)
                assertTrue(t.start >= at(9) && t.end <= at(17))
                assertTrue(meetings.none { it.start < t.end && it.end > t.start })
                assertTrue(result.take(i).none { it.slot.start < t.end && it.slot.end > t.start })
            }
            for (group in blocks(*meetings.toTypedArray())) {
                for ((i, card) in group.cards.withIndex()) {
                    for (other in group.cards.take(i)) {
                        if (other.range.end > card.range.start) {
                            assertTrue(other.column + other.span <= card.column ||
                                card.column + card.span <= other.column)
                        }
                    }
                }
            }
        }
    }

    @Test fun onlyGoogleReceivesAccount() {
        val link = "https://meet.google.com/abc-defg-hij?authuser=2&x=y"
        val account = "one+alias@example.com"
        assertEquals("https://meet.google.com/abc-defg-hij?x=y&authuser=one%2Balias%40example.com",
            joinUrl(link, account))
        val zoom = "https://tenant.zoom.us/j/98765?pwd=code"
        assertEquals(zoom, joinUrl(zoom,account))
        assertEquals(zoom, conferenceLink("A note ($zoom)."))
        assertNull(conferenceLink("https://meet.google.com.invalid/abc-defg-hij"))
        assertNull(conferenceLink("http://meet.google.com/abc-defg-hij"))
        assertNull(conferenceLink("https://me@zoom.us/j/123"))
        assertNull(conferenceLink("https://zoom.us:1234/j/123"))
        assertNull(conferenceLink("https://unrelated.example"))
    }
}
