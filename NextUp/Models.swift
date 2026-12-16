import Foundation

struct Meeting: Identifiable, Hashable, Sendable, Codable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let calendarName: String
    let calendarColor: String
    let account: String
}

struct GCalCalendar: Identifiable, Hashable, Sendable, Codable {
    let id: String
    let account: String
    let summary: String
    let backgroundColor: String
    let isPrimary: Bool
    let isSelectedInGoogle: Bool
    let isCustom: Bool

    init(id: String, account: String, summary: String, backgroundColor: String, isPrimary: Bool, isSelectedInGoogle: Bool, isCustom: Bool = false) {
        self.id = id
        self.account = account
        self.summary = summary
        self.backgroundColor = backgroundColor
        self.isPrimary = isPrimary
        self.isSelectedInGoogle = isSelectedInGoogle
        self.isCustom = isCustom
    }
}

struct CustomCalendar: Codable, Hashable, Sendable {
    let id: String
    let account: String
    let summary: String
    let color: String
}

struct AccountError: Sendable {
    let account: String
    let message: String
    let isAuthFailure: Bool
}

struct MeetingLoadResult: Sendable {
    var successful: [CalendarKey: [Meeting]] = [:]
    var meetings: [Meeting] { MeetingLoader.merge(successful.values.flatMap { $0 }) }
    var errors: [AccountError] = []
}
