import Foundation

enum RSVP: String, Codable, Sendable {
    case accepted, declined, tentative, needsAction

    var action: String {
        switch self {
        case .accepted: "Accept"
        case .declined: "Decline"
        case .tentative: "Maybe"
        case .needsAction: "Respond"
        }
    }

    var label: String? {
        switch self {
        case .tentative: "Tentative"
        case .needsAction: "Awaiting reply"
        case .accepted, .declined: nil
        }
    }
}

/// Kept only in memory. Join URLs may contain conference passcodes.
struct MeetingAccess: Hashable, Sendable {
    let eventID: String
    let replyAddress: String?
    let join: URL?
    let calendar: URL?
}

struct Meeting: Identifiable, Hashable, Sendable, Codable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let calendarName: String
    let calendarColor: String
    let account: String
    // Optional for old offline schedules and calendars without RSVP information.
    var response: RSVP?
    var invitationID: String?
    var access: MeetingAccess? = nil
    enum CodingKeys: String, CodingKey {
        case id, title, start, end, calendarName, calendarColor, account, response, invitationID
    }
    var unconfirmed: Bool { response?.label != nil }
    var canRespond: Bool { access?.replyAddress != nil }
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
    var allDayBusy: [CalendarKey: [DateInterval]] = [:]
    var declined: [CalendarKey: Set<String>] = [:]
    var meetings: [Meeting] {
        MeetingLoader.merge(successful.values.flatMap { $0 }, excluding: Set(declined.values.joined()))
    }
    var errors: [AccountError] = []
}
