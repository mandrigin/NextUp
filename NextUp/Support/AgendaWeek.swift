import Foundation

/// The rest of today and the next six local dates, independent of the countdown window.
struct AgendaWeek {
    static let dayCount = 7

    struct Day: Identifiable {
        let date: Date
        let offset: Int
        let blocks: [Block]
        let includesFeatured: Bool

        var id: Date { date }
    }

    struct Block: Identifiable {
        let meetings: [Meeting]
        let interval: DateInterval
        let count: Int
        let overlaps: Bool
        let freeBefore: DateInterval?

        // An overnight meeting can be first in two different day sections.
        var id: String { "\(meetings[0].id)@\(interval.start.timeIntervalSinceReferenceDate)" }
    }

    let featured: Meeting?
    let days: [Day]
    var hasRows: Bool { days.contains { !$0.blocks.isEmpty } }

    static func end(from now: Date, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: dayCount, to: calendar.startOfDay(for: now))!
    }

    init(meetings: [Meeting], now: Date, calendar: Calendar = .current) {
        let featured = Glance(meetings: meetings, now: now).featured
        self.featured = featured
        let today = calendar.startOfDay(for: now)
        let end = Self.end(from: now, calendar: calendar)
        // MeetingLoader supplies the merged schedule in start order.
        var remaining = meetings.filter {
            $0.response != .declined && $0.end > now && $0.start < end
        }[...]
        // A live meeting that started before midnight belongs under Today.
        func day(of meeting: Meeting) -> Date {
            calendar.startOfDay(for: max(meeting.start, now))
        }
        var grouped: [Date: [Block]] = [:]
        var previousEnd: Date?
        while let first = remaining.popFirst() {
            var calls = [first]
            var busyUntil = first.end
            var overlaps = false
            // Use the furthest end so a short call nested in a long one never creates a false gap.
            while let next = remaining.first, next.start <= busyUntil {
                overlaps = overlaps || next.start < busyUntil
                busyUntil = max(busyUntil, next.end)
                calls.append(remaining.removeFirst())
            }
            let interval = DateInterval(start: first.start, end: busyUntil)
            let gap = previousEnd.flatMap { end in
                calendar.isDate(end, inSameDayAs: first.start) ? DateInterval(start: end, end: first.start) : nil
            }
            previousEnd = busyUntil
            // The spotlight already shows a lone first call. Keep it in the list
            // when it belongs to a group or separates two stretches of free time.
            if first.id == featured?.id && calls.count == 1 && gap == nil { continue }
            // Group before splitting at midnight so overnight calls still block time.
            for (date, rows) in Dictionary(grouping: calls, by: day) {
                let freeBefore = date == day(of: first) ? gap : nil
                if overlaps, let tomorrow = calendar.date(byAdding: .day, value: 1, to: date) {
                    // A call starting yesterday must also appear alongside a call
                    // it conflicts with today. Clip the drawing, not the event.
                    let visible = calls.filter { $0.start < tomorrow && $0.end > date }
                    let conflict = zip(visible, visible.dropFirst()).contains { $1.start < $0.end }
                    let entries = conflict ? visible : rows
                    let slice = DateInterval(start: max(date, entries[0].start),
                                             end: min(tomorrow, entries.map(\.end).max()!))
                    grouped[date, default: []].append(Block(
                        meetings: entries, interval: slice, count: entries.count,
                        overlaps: conflict, freeBefore: freeBefore
                    ))
                    continue
                }
                grouped[date, default: []].append(Block(
                    meetings: rows, interval: interval, count: calls.count, overlaps: overlaps,
                    freeBefore: freeBefore
                ))
            }
        }
        let featuredDay = featured.map(day)
        days = (0..<Self.dayCount).map { offset in
            let date = calendar.date(byAdding: .day, value: offset, to: today)!
            return Day(date: date, offset: offset, blocks: grouped[date] ?? [], includesFeatured: date == featuredDay)
        }
    }
}
