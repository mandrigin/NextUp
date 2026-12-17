import Foundation

/// A local preference shared by all calendars on this Mac.
struct HiddenMeetings {
    private static let defaultsKey = "hiddenMeetingTitles"
    private let defaults: UserDefaults
    private var entries: [String: String] = [:]

    init(defaults: UserDefaults) {
        self.defaults = defaults
        for title in defaults.stringArray(forKey: Self.defaultsKey) ?? [] {
            let cleaned = Self.clean(title)
            if !cleaned.isEmpty { entries[cleaned.lowercased()] = cleaned }
        }
    }

    private static func clean(_ title: String) -> String {
        title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    var titles: [String] {
        entries.values.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    func contains(_ title: String) -> Bool {
        entries[Self.clean(title).lowercased()] != nil
    }

    mutating func hide(_ title: String) {
        let cleaned = Self.clean(title)
        guard !cleaned.isEmpty, entries[cleaned.lowercased()] == nil else { return }
        entries[cleaned.lowercased()] = cleaned
        defaults.set(titles, forKey: Self.defaultsKey)
    }

    mutating func show(_ title: String) {
        entries.removeValue(forKey: Self.clean(title).lowercased())
        defaults.set(titles, forKey: Self.defaultsKey)
    }

    func visible(_ meetings: [Meeting]) -> [Meeting] {
        entries.isEmpty ? meetings : meetings.filter { !contains($0.title) }
    }
}
