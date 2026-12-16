import Foundation

/// Only the information safe to show in the Dock, even when the agenda is closed.
struct DockState: Equatable {
    let countdown: Countdown?
    let stale: Bool
    let nextUpdate: Date?

    init(meetings: [Meeting], now: Date, stale: Bool) {
        self.stale = stale
        let featured = Glance(meetings: meetings, now: now).featured
        countdown = featured.map { Countdown($0, now: now) }

        // A change of featured call can precede the next change of digits.
        let upcoming = meetings.first { $0.start > now && $0.response != .declined }
        let horizon = Double(Glance.windowHours * 3600)
        nextUpdate = [
            countdown?.nextTick,
            featured?.start.addingTimeInterval(Glance.startHighlight),
            upcoming?.start,
            upcoming?.start.addingTimeInterval(-horizon + 0.01)
        ].compactMap { $0 }.filter { $0 > now }.min()
    }

    struct Countdown: Equatable {
        let live: Bool
        let unconfirmed: Bool
        let label: String
        let progress: Double
        let nextTick: Date

        init(_ meeting: Meeting, now: Date) {
            live = meeting.isLive(at: now)
            unconfirmed = meeting.unconfirmed
            let target = live ? meeting.end : meeting.start
            let reading = CounterReading(interval: target.timeIntervalSince(now))
            let remaining: Double
            switch reading {
            case let .coarse(hours, minutes):
                if hours == 0 { label = "\(minutes)m" }
                else if minutes == 0 { label = "\(hours)h" }
                else { label = String(format: "%dh%02d", hours, minutes) }
                remaining = Double(hours * 60 + minutes) * 60
                // Minutes round to nearest. Cross the half-minute boundary before redrawing.
                nextTick = target.addingTimeInterval(-max(120, remaining - 30) + 0.01)
            case let .precise(minutes, seconds):
                label = reading.label
                remaining = Double(minutes * 60 + seconds)
                nextTick = target.addingTimeInterval(1 - remaining)
            }
            // Fill over the final hour, then drain over the meeting's duration.
            // Quantize the arc with the digits so they always change together.
            progress = live ? min(1, remaining / meeting.end.timeIntervalSince(meeting.start))
                            : max(0, 1 - remaining / 3600)
        }
    }
}
