import Foundation

struct AgendaAvailability {
    struct Block {
        let interval: DateInterval
        let title: String?
    }

    enum Failure: Error {
        case noSelection, incomplete, outsideWeek(Date)
    }

    let updated: Date
    let blocks: [Block]
}

struct CalendarKey: Codable, Hashable, Sendable {
    let account: String
    let id: String

    init(_ calendar: GCalCalendar) {
        account = calendar.account
        id = calendar.id
    }
}

struct AgendaCache: Codable {
    // Limit how long we trust a saved schedule even when it covers a longer period.
    private static let snapshotLifetime: TimeInterval = 24 * 3600

    struct Snapshot: Codable {
        let updated: Date
        let meetings: [Meeting]
        var declined: Set<String>?
        var through: Date?
        var allDayBusy: [DateInterval]?
    }

    var calendars: [GCalCalendar] = []
    private(set) var snapshots: [CalendarKey: Snapshot] = [:]

    // Missing means a failed request. A successful empty array really does clear a calendar.
    mutating func apply(_ result: MeetingLoadResult, at date: Date, through: Date? = nil) {
        for (key, events) in result.successful {
            snapshots[key] = Snapshot(updated: date, meetings: events, declined: result.declined[key],
                                      through: through, allDayBusy: result.allDayBusy[key])
        }
    }

    /// Scheduling only reads the agenda. A missing snapshot must never look like an empty day.
    func availability(in window: DateInterval, selected: Set<String>, now: Date,
                      hidden: HiddenMeetings) throws -> AgendaAvailability {
        guard !selected.isEmpty else { throw AgendaAvailability.Failure.noSelection }
        let end = AgendaWeek.end(from: now)
        guard window.end <= end else { throw AgendaAvailability.Failure.outsideWeek(end) }
        let keys = Set(calendars.filter { selected.contains($0.id) }.map(CalendarKey.init))
        guard Set(keys.map(\.id)) == selected else { throw AgendaAvailability.Failure.incomplete }
        var blocks: [AgendaAvailability.Block] = []
        var updated = now
        func overlaps(_ item: DateInterval) -> Bool { item.start < window.end && item.end > window.start }
        for key in keys {
            guard let snapshot = snapshots[key], snapshot.updated <= now,
                  snapshot.updated.addingTimeInterval(Self.snapshotLifetime) > now,
                  let through = snapshot.through, through >= window.end,
                  let allDay = snapshot.allDayBusy else { throw AgendaAvailability.Failure.incomplete }
            updated = min(updated, snapshot.updated)
            for item in allDay where overlaps(item) {
                blocks.append(.init(interval: item, title: nil))
            }
        }
        var agenda = self
        agenda.snapshots = snapshots.filter { keys.contains($0.key) }
        for meeting in agenda.meetings where meeting.start < window.end && meeting.end > window.start {
            let interval = DateInterval(start: meeting.start, end: meeting.end)
            blocks.append(.init(interval: interval, title: hidden.contains(meeting.title) ? nil : meeting.title))
        }
        return AgendaAvailability(updated: updated, blocks: blocks)
    }

    mutating func retain(accounts: [String], selected: Set<String>, now: Date) {
        calendars.removeAll { !accounts.contains($0.account) }
        let valid = Set(calendars.filter { selected.contains($0.id) }.map(CalendarKey.init))
        snapshots = snapshots.filter {
            valid.contains($0.key) && $0.value.updated.addingTimeInterval(Self.snapshotLifetime) > now
        }
    }

    var meetings: [Meeting] {
        // An older copy from a failed calendar must not override a fresh RSVP.
        var latest: [String: Date] = [:]
        for snapshot in snapshots.values {
            for id in snapshot.declined ?? [] { latest[id] = max(latest[id] ?? .distantPast, snapshot.updated) }
            for event in snapshot.meetings where event.response != nil {
                if let id = event.invitationID { latest[id] = max(latest[id] ?? .distantPast, snapshot.updated) }
            }
        }
        var hidden = Set<String>()
        var events: [Meeting] = []
        for snapshot in snapshots.values {
            hidden.formUnion((snapshot.declined ?? []).filter { latest[$0] == snapshot.updated })
            events += snapshot.meetings.filter { event in
                guard let id = event.invitationID, let date = latest[id] else { return true }
                return snapshot.updated >= date
            }
        }
        return MeetingLoader.merge(events, excluding: hidden)
    }
    var lastUpdated: Date? { snapshots.values.map(\.updated).min() }

    static let location = ClientFile.installedLocation.deletingLastPathComponent()
        .appendingPathComponent("agenda-v1.json")

    static func read(from url: URL = location) -> AgendaCache {
        guard let data = try? Data(contentsOf: url) else { return AgendaCache() }
        return (try? JSONDecoder().decode(Self.self, from: data)) ?? AgendaCache()
    }

    func save(to url: URL = location) throws {
        if calendars.isEmpty {
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            return
        }
        try writePrivateFile(JSONEncoder().encode(self), to: url)
    }
}
