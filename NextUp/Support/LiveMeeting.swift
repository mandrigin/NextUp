import Foundation

extension Meeting {
    func isLive(at date: Date) -> Bool { start <= date && date < end }
}

struct LiveDismissals {
    private struct Occurrence: Equatable {
        let id: String
        let start: Date

        init(_ meeting: Meeting) {
            id = meeting.id
            start = meeting.start
        }
    }

    private var dismissed: [Occurrence] = []

    mutating func dismiss(_ meeting: Meeting, at now: Date) -> Bool {
        guard meeting.isLive(at: now), !contains(meeting) else { return false }
        dismissed.append(Occurrence(meeting))
        return true
    }

    func contains(_ meeting: Meeting) -> Bool {
        dismissed.contains(Occurrence(meeting))
    }

    mutating func prune(_ meetings: [Meeting], at now: Date) {
        let live = meetings.filter { $0.isLive(at: now) }.map(Occurrence.init)
        dismissed.removeAll { !live.contains($0) }
    }

    mutating func undo() { _ = dismissed.popLast() }
}

// Choose an axis once per gesture. Only deliberate horizontal movement counts.
// Commit on finger lift so reversing the swipe can cancel it.
struct MeetingSwipe {
    static let threshold = 72.0
    private var x = 0.0
    private var y = 0.0
    private var horizontal: Bool?

    var distance: Double { horizontal == true ? x : 0 }
    var ready: Bool { abs(distance) >= Self.threshold }

    mutating func move(dx: Double, dy: Double) -> Bool {
        x += dx
        y += dy
        if horizontal == nil && max(abs(x), abs(y)) >= 5 {
            horizontal = abs(x) > abs(y) * 1.4
        }
        return horizontal == true
    }
}

struct IdleCountdown {
    private var dimmedAt: TimeInterval?

    mutating func dimNow(at uptime: TimeInterval) { dimmedAt = uptime }
    mutating func wake() { dimmedAt = nil }

    mutating func remaining(at uptime: TimeInterval, idle: TimeInterval, delay: Int) -> Double {
        if let dimmedAt {
            // Ignore the tail of the dismiss gesture, never the next deliberate input.
            if uptime - idle <= dimmedAt + 0.35 { return 0 }
            self.dimmedAt = nil
        }
        return max(0, Double(delay) - idle)
    }

    static func progress(remaining: Double, delay: Int) -> Double? {
        guard remaining > 0, delay > 0 else { return nil }
        return min(1, remaining / Double(delay))
    }
}
