import Foundation

struct CalendarKey: Codable, Hashable, Sendable {
    let account: String
    let id: String

    init(_ calendar: GCalCalendar) {
        account = calendar.account
        id = calendar.id
    }
}

struct AgendaCache: Codable {
    struct Snapshot: Codable {
        let updated: Date
        let meetings: [Meeting]
    }

    var calendars: [GCalCalendar] = []
    private(set) var snapshots: [CalendarKey: Snapshot] = [:]

    // Missing means a failed request. A successful empty array really does clear a calendar.
    mutating func apply(_ result: MeetingLoadResult, at date: Date) {
        for (key, events) in result.successful {
            snapshots[key] = Snapshot(updated: date, meetings: events)
        }
    }

    mutating func retain(accounts: [String], selected: Set<String>, now: Date) {
        calendars.removeAll { !accounts.contains($0.account) }
        let valid = Set(calendars.filter { selected.contains($0.id) }.map(CalendarKey.init))
        snapshots = snapshots.filter {
            valid.contains($0.key) && $0.value.updated.addingTimeInterval(MeetingLoader.horizon) > now
        }
    }

    var meetings: [Meeting] { MeetingLoader.merge(snapshots.values.flatMap(\.meetings)) }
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
