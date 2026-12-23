import Foundation

enum RelativeTime {
    static func minutes(from earlier: Date, to later: Date) -> Int {
        Int((later.timeIntervalSince(earlier) / 60).rounded())
    }

    static func duration(_ minutes: Int) -> String {
        guard minutes >= 60 else { return "\(max(minutes, 0)) min" }
        let hours = minutes / 60
        let rest = minutes % 60
        return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
    }

    static func until(_ date: Date, now: Date) -> String {
        "in " + duration(minutes(from: now, to: date))
    }

    static func clock(_ date: Date, relativeTo now: Date) -> String {
        if Calendar.current.isDate(date, inSameDayAs: now) {
            return date.formatted(.dateTime.hour().minute())
        }
        return date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }

    static func range(of interval: DateInterval) -> String {
        let start = interval.start.formatted(date: .omitted, time: .shortened)
        return start + " – " + clock(interval.end, relativeTo: interval.start)
    }

    static func range(of meeting: Meeting, now: Date) -> String {
        "\(clock(meeting.start, relativeTo: now)) – \(meeting.end.formatted(.dateTime.hour().minute()))"
    }
}

extension RelativeTime {
    static func countdown(to date: Date, now: Date) -> String {
        CounterReading(interval: date.timeIntervalSince(now)).label
    }
}

enum CounterReading: Equatable {
    case precise(minutes: Int, seconds: Int)
    case coarse(hours: Int, minutes: Int)

    init(interval: TimeInterval) {
        if interval <= 120 {
            let total = max(0, Int(ceil(interval)))
            self = .precise(minutes: total / 60, seconds: total % 60)
        } else {
            let total = Int((interval / 60).rounded())
            self = .coarse(hours: total / 60, minutes: total % 60)
        }
    }

    var label: String {
        switch self {
        case let .precise(minutes, seconds):
            return String(format: "%d:%02d", minutes, seconds)
        case let .coarse(hours, minutes):
            return RelativeTime.duration(hours * 60 + minutes)
        }
    }

    var spoken: String {
        switch self {
        case let .precise(minutes, seconds): return "\(minutes) minutes, \(seconds) seconds"
        case .coarse: return label
        }
    }
}
