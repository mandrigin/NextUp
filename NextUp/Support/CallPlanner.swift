import Foundation

struct CallRequest: Equatable {
    var day: Date
    var minutes = 20
    var startMinute = 9 * 60
    var endMinute = 17 * 60

    func window(now: Date, calendar: Calendar) -> DateInterval? {
        let start = calendar.startOfDay(for: day)
        func clock(_ minute: Int) -> Date? {
            if minute == 1440 { return calendar.date(byAdding: .day, value: 1, to: start) }
            guard let date = calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: start,
                                           matchingPolicy: .strict), calendar.isDate(date, inSameDayAs: day)
            else { return nil }
            return date
        }
        guard (5...240).contains(minutes), startMinute >= 0, endMinute <= 1440, startMinute < endMinute,
              let first = clock(startMinute), let last = clock(endMinute),
              last.timeIntervalSince(max(first, now)) >= Double(minutes * 60) else { return nil }
        return DateInterval(start: first, end: last)
    }
}

/// Deterministic parsing for Check only. AI chat bypasses this parser.
struct CallConversation {
    enum Turn: Equatable {
        case reply(String)
        case search(CallRequest)
    }

    private var day: Date?
    private var length: Int?
    private var hours = 540..<1020
    private var exactStart: Int?
    var best: DateInterval?

    mutating func receive(_ input: String, now: Date, calendar: Calendar) -> Turn {
        let text = input.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if text.contains(/\b(book it|book that|send (an? |the )?invite|schedule it|send it|reserve it)\b/) {
            return .reply("I can check availability and suggest times. Use the copy button beside a time to share it. I can’t send invitations.")
        }
        let date = Self.date(in: text, now: now, calendar: calendar)
        let duration = Self.duration(in: text)
        let later = text.contains(/\b(later|after that)\b/)
        let earlier = text.contains(/\b(earlier|before that)\b/)
        let nextDay = text.contains(/\b(next day|day after that|following day)\b/)
        let anytime = text.contains(/\b(anytime|any time|all day|whole day|start over)\b/)
        if text.contains(/\b(yesterday|last week)\b|\b\d{4}-\d{1,2}-\d{1,2}\b|\b\d{1,2}\.\d{1,2}\.\d{4}\b/), date == nil {
            return .reply("I need a date from today onward. Which day works for you?")
        }
        if let duration, !(5...240).contains(duration) {
            return .reply("How long should the call be? I can look for 5 to 240 minutes.")
        }
        if let date { day = date }
        else if nextDay, let previous = day { day = calendar.date(byAdding: .day, value: 1, to: previous) }
        if let duration { length = duration }

        // A complete, new question starts with ordinary working hours.
        // A partial follow-up keeps whichever details the user did not change.
        if date != nil && duration != nil {
            hours = 540..<1020
            exactStart = nil
        }
        let clock = Self.clockWindow(in: text)
        if let clock {
            switch clock {
            case .invalid: return .reply("Which hours should I check? Try “between 10 and 11:30” or “after 2 pm”.")
            case .range(let range):
                hours = range
                exactStart = nil
            case .at(let start): exactStart = start
            }
        } else if anytime {
            hours = 540..<1020
            exactStart = nil
        } else if (later || earlier) && date == nil && !nextDay {
            guard let best, let day, calendar.isDate(best.start, inSameDayAs: day) else {
                return .reply("What time should I use as a starting point? Try “after 2 pm”.")
            }
            func minute(_ date: Date) -> Int {
                calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
            }
            let low = later ? minute(best.end) : hours.lowerBound
            let high = earlier ? minute(best.start) : hours.upperBound
            guard low < high, calendar.isDate(best.end, inSameDayAs: day) || earlier else {
                return .reply("There’s no more room in that window. Want to try another day?")
            }
            exactStart = nil
            // Use this bound for this search only, keeping the original hours for a different day.
            if let length { return .search(CallRequest(day: day, minutes: length, startMinute: low, endMinute: high)) }
        } else if date == nil && duration == nil && !nextDay && !text.contains(/\b(again|retry|recheck)\b/) {
            return .reply("I can help find a time for a call. Try “20 minutes tomorrow” or “Friday afternoon for half an hour”.")
        }

        guard let day else { return .reply("Which day should I check? You can say “tomorrow” or “Friday”.") }
        guard let length else { return .reply("How long do you need on \(day.formatted(.dateTime.weekday(.wide)))?") }
        return .search(CallRequest(day: day, minutes: length, startMinute: exactStart ?? hours.lowerBound,
                                   endMinute: exactStart.map { $0 + length } ?? hours.upperBound))
    }

    private static func duration(in text: String) -> Int? {
        if text.contains(/\b(half (an? )?hour|half-hour)\b/) { return 30 }
        if text.contains(/\b(an|one) hour\b/) { return 60 }
        if let match = text.firstMatch(of: /\b(\d{1,3})[\s-]*(minutes?|mins?|m|hours?|hrs?|h)\b/) {
            return (Int(match.1) ?? 0) * (match.2.first == "h" ? 60 : 1)
        }
        if let match = text.wholeMatch(of: /(?:(?:can we |could we )?make it |for )?(\d{1,3})(?: instead)?[?.!]?/) {
            return Int(match.1)
        }
        return nil
    }

    private enum ClockWindow { case range(Range<Int>), at(Int), invalid }

    private static func clockWindow(in input: String) -> ClockWindow? {
        let text = input.replacing(/\bnoon\b/, with: "12pm").replacing(/\blunch\b/, with: "1pm")
        func clock(_ token: Substring) -> Int? {
            let time = token.replacingOccurrences(of: " ", with: "")
            guard let m = time.wholeMatch(of: /(\d{1,2})(?::(\d\d))?(am|pm)?/), var h = Int(m.1) else { return nil }
            let minutes = m.2.flatMap { Int($0) } ?? 0
            guard minutes < 60, h < 24 else { return nil }
            if let suffix = m.3 {
                guard (1...12).contains(h) else { return nil }
                h = h % 12 + (suffix == "pm" ? 12 : 0)
            } else if (1...7).contains(h) && m.1.first != "0" && !input.contains("morning") {
                h += 12
            }
            return h * 60 + minutes
        }
        if let m = text.firstMatch(of: /\b(?:between|from)\s+(\d{1,2}(?::\d\d)?(?:\s*[ap]m)?)\s*(?:to|and|until|[-–])\s*(\d{1,2}(?::\d\d)?(?:\s*[ap]m)?)\b/) {
            guard let low = clock(m.1), let high = clock(m.2), low < high else { return .invalid }
            return .range(low..<high)
        }
        if let m = text.firstMatch(of: /\b(after|before|until|by|at|from|around)\s+(\d{1,2}(?::\d\d)?(?:\s*[ap]m)?)\b/) {
            guard let minute = clock(m.2) else { return .invalid }
            switch m.1 {
            case "after", "from": return .range(minute..<(minute >= 1020 ? 1440 : 1020))
            case "before", "until", "by": return .range((minute <= 540 ? max(0, minute - 120) : 540)..<minute)
            default: return .at(minute)
            }
        }
        if let time = text.firstMatch(of: /\b(\d{1,2}:\d\d(?:\s*[ap]m)?|\d{1,2}\s*[ap]m)\b/) {
            return clock(time.1).map(ClockWindow.at) ?? .invalid
        }
        if text.contains(/\bmorning\b/) { return .range(540..<720) }
        if text.contains(/\bafternoon\b/) { return .range(720..<1020) }
        if text.contains(/\bevening\b/) { return .range(1020..<1260) }
        return nil
    }

    private static func date(in text: String, now: Date, calendar: Calendar) -> Date? {
        let today = calendar.startOfDay(for: now)
        let day: Date?
        func exact(_ year: Int?, _ month: Int?, _ d: Int?) -> Date? {
            guard let year, let month, let d else { return nil }
            let components = DateComponents(year: year, month: month, day: d)
            guard components.isValidDate(in: calendar) else { return nil }
            return calendar.date(from: components)
        }
        if let date = text.firstMatch(of: /\b(\d{4})-(\d{1,2})-(\d{1,2})\b/) {
            day = exact(Int(date.1), Int(date.2), Int(date.3))
        } else if let date = text.firstMatch(of: /\b(\d{1,2})\.(\d{1,2})\.(\d{4})\b/) {
            day = exact(Int(date.3), Int(date.2), Int(date.1))
        } else if let date = namedDate(in: text, today: today, calendar: calendar) {
            day = date
        } else if text.contains(/\bday after tomorrow\b/) {
            day = calendar.date(byAdding: .day, value: 2, to: today)
        } else if text.contains(/\btomorrow\b/) {
            day = calendar.date(byAdding: .day, value: 1, to: today)
        } else if text.contains(/\btoday\b/) {
            day = today
        } else if let weekday = text.firstMatch(of: /\b(sunday|monday|tuesday|wednesday|thursday|friday|saturday)\b/) {
            let names = ["sunday","monday","tuesday","wednesday","thursday","friday","saturday"]
            guard let index = names.firstIndex(of: String(weekday.1)) else { return nil }
            let delta = (index + 1 - calendar.component(.weekday, from: today) + 7) % 7
            day = calendar.date(byAdding: .day, value: delta == 0 ? 7 : delta, to: today)
        } else {
            return nil
        }
        guard let day, day >= today else { return nil }
        return day
    }

    private static func namedDate(in text: String, today: Date, calendar: Calendar) -> Date? {
        var english = calendar
        english.locale = Locale(identifier: "en_US_POSIX")
        for (index, name) in english.monthSymbols.enumerated() {
            let short = english.shortMonthSymbols[index].lowercased()
            let month = "(?:\(NSRegularExpression.escapedPattern(for: name.lowercased()))|\(NSRegularExpression.escapedPattern(for: short)))"
            for pattern in [#"\b\#(month)\s+(\d{1,2})(?:st|nd|rd|th)?\b"#,
                            #"\b(\d{1,2})(?:st|nd|rd|th)?\s+\#(month)\b"#] {
                guard let regex = try? Regex(pattern + #"(?:,?\s+(\d{4})\b)?"#),
                      let match = text.firstMatch(of: regex), let token = match[1].substring,
                      let number = Int(token) else { continue }
                let year = match[2].substring.flatMap { Int($0) }
                var date = DateComponents(year: year ?? calendar.component(.year, from: today), month: index + 1, day: number)
                if year == nil, let candidate = calendar.date(from: date), candidate < today { date.year? += 1 }
                return date.isValidDate(in: calendar) ? calendar.date(from: date) : nil
            }
        }
        return nil
    }
}

struct CallSlot: Identifiable, Equatable, Sendable {
    let interval: DateInterval
    let gap: DateInterval
    var id: Date { interval.start }

    /// Clip to the requested day and merge across calendars. Touching endpoints are legal.
    static func candidates(in window: DateInterval, busy: [DateInterval], minutes: Int,
                           now: Date, calendar: Calendar) -> [Self] {
        let duration = Double(minutes * 60)
        guard duration > 0 else { return [] }
        var cursor = max(window.start, now)
        var gaps: [DateInterval] = []
        func addGap(until end: Date) {
            if end.timeIntervalSince(cursor) >= duration { gaps.append(DateInterval(start: cursor, end: end)) }
        }
        for block in busy.sorted(by: { $0.start < $1.start }) where block.end > cursor {
            if block.start >= window.end { break }
            addGap(until: block.start)
            cursor = max(cursor, block.end)
        }
        addGap(until: window.end)

        var choices: [(slot: Self, score: Int)] = []
        for gap in gaps {
            // Search at minute precision so an exact fit at e.g. 10:07 is still usable.
            var date = Date(timeIntervalSince1970: ceil(gap.start.timeIntervalSince1970 / 60) * 60)
            while date.addingTimeInterval(duration) <= gap.end {
                let interval = DateInterval(start: date, duration: duration)
                defer { date.addTimeInterval(60) }
                guard calendar.timeZone.secondsFromGMT(for: interval.start) ==
                        calendar.timeZone.secondsFromGMT(for: interval.end) else { continue }
                let minute = calendar.component(.minute, from: date)
                let buffer = min(date.timeIntervalSince(gap.start), gap.end.timeIntervalSince(interval.end))
                let roundness = minute % 30 == 0 ? 12 : minute % 15 == 0 ? 9 : minute % 5 == 0 ? 6 : 0
                let hour = calendar.component(.hour, from: date)
                let score = roundness + min(10, Int(buffer / 60)) + ([10, 14].contains(hour) ? 2 : 0)
                choices.append((Self(interval: interval, gap: gap), score))
            }
        }
        choices.sort { $0.score == $1.score ? $0.slot.id < $1.slot.id : $0.score > $1.score }
        // Spread the shortlist across the day, then fill in shorter gaps.
        var result: [Self] = []
        for spacing in [max(window.duration / 3, duration), max(window.duration / 8, duration), duration] {
            for (slot, _) in choices {
                guard result.allSatisfy({ abs(slot.id.timeIntervalSince($0.id)) >= spacing }) else { continue }
                result.append(slot)
                if result.count == 9 { return result }
            }
        }
        return result
    }
}
