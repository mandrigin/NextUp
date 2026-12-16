import Foundation

struct Glance {
    static let windowHours = 4
    static let startHighlight: TimeInterval = 60
    let visible: [Meeting]
    let featured: Meeting?

    init(meetings: [Meeting], now: Date, hours: Int = Glance.windowHours) {
        let horizon = now.addingTimeInterval(Double(hours) * 3600)
        visible = meetings.filter { $0.response != .declined && $0.end > now && $0.start < horizon }
        // Keep the start visible briefly, then prioritize the next upcoming call.
        featured = visible.last { $0.start <= now && now.timeIntervalSince($0.start) < Self.startHighlight }
            ?? visible.first { $0.start > now } ?? visible.first
    }

    // Keep the next meeting in place when a later invitation needs a reply.
    func pendingReminder(at now: Date, leadMinutes: Int) -> Meeting? {
        visible.first { event in
            event.unconfirmed && event.id != featured?.id && event.start > now &&
            event.start.timeIntervalSince(now) < Double(leadMinutes + 60) * 60
        }
    }

    static func intensity(secondsToStart seconds: TimeInterval, leadMinutes: Int, faint: Bool, unconfirmed: Bool = false) -> Double {
        let floor = faint ? 0.13 : 0.0
        if seconds <= 0 {
            return max(floor, min(1, (60 + seconds) / 15))
        }
        guard leadMinutes > 0 else { return floor }
        // Give an outstanding invitation a full extra hour to fade in. It
        // reaches full intensity as the normal meeting ramp would begin.
        let progress = unconfirmed
            ? min(1, max(0, 1 - (seconds - Double(60 * leadMinutes)) / 3600))
            : max(0, 1 - seconds / Double(60 * leadMinutes))
        return floor + (1 - floor) * progress
    }
}
