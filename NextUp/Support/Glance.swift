import Foundation

struct Glance {
    let visible: [Meeting]
    let featured: Meeting?

    init(meetings: [Meeting], now: Date, hours: Int = 4) {
        let horizon = now.addingTimeInterval(Double(hours) * 3600)
        visible = meetings.filter { $0.end > now && $0.start < horizon }
        // Keep the start visible briefly, then prioritize the next upcoming call.
        featured = visible.last { $0.start <= now && now.timeIntervalSince($0.start) < 60 }
            ?? visible.first { $0.start > now } ?? visible.first
    }

    static func intensity(secondsToStart seconds: TimeInterval, leadMinutes: Int, faint: Bool) -> Double {
        let floor = faint ? 0.13 : 0.0
        if seconds <= 0 {
            return max(floor, min(1, (60 + seconds) / 15))
        }
        guard leadMinutes > 0 else { return floor }
        let progress = max(0, 1 - seconds / Double(60 * leadMinutes))
        return floor + (1 - floor) * progress
    }
}
