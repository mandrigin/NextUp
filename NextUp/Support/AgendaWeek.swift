import Foundation

/// The rest of today and the next six local dates, independent of the countdown window.
struct AgendaWeek {
    static let dayCount = 7

    struct Day: Identifiable {
        let date: Date
        let offset: Int
        let meetings: [Meeting]
        let includesFeatured: Bool

        var id: Date { date }
    }

    let featured: Meeting?
    let days: [Day]
    var hasRows: Bool { days.contains { !$0.meetings.isEmpty } }

    static func end(from now: Date, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: dayCount, to: calendar.startOfDay(for: now))!
    }

    init(meetings: [Meeting], now: Date, calendar: Calendar = .current) {
        let featured = Glance(meetings: meetings, now: now).featured
        self.featured = featured
        let today = calendar.startOfDay(for: now)
        let end = Self.end(from: now, calendar: calendar)
        let others = meetings.filter {
            $0.id != featured?.id && $0.response != .declined && $0.end > now && $0.start < end
        }
        // A live meeting that started before midnight belongs under Today.
        func day(of meeting: Meeting) -> Date {
            calendar.startOfDay(for: max(meeting.start, now))
        }
        let grouped = Dictionary(grouping: others, by: day)
        let featuredDay = featured.map(day)
        days = (0..<Self.dayCount).map { offset in
            let date = calendar.date(byAdding: .day, value: offset, to: today)!
            return Day(date: date, offset: offset, meetings: grouped[date] ?? [], includesFeatured: date == featuredDay)
        }
    }
}
