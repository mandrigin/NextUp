import Foundation

struct GCalEvent: Decodable, Sendable {
    let id: String
    let iCalUID: String?
    let originalStartTime: Time?
    let summary: String?
    let etag: String?
    let hangoutLink: String?
    let htmlLink: String?
    let location: String?
    let description: String?
    let conferenceData: Conference?
    let organizer: Organizer?
    let recurringEventId: String?
    let recurrence: [String]?
    let status: String?
    let transparency: String?
    let eventType: String?
    let start: Time?
    let end: Time?
    let attendees: [Attendee]?

    struct Conference: Decodable, Sendable {
        struct Entry: Decodable, Sendable {
            let entryPointType: String?
            let uri: String?
        }
        let entryPoints: [Entry]?
    }

    struct Organizer: Decodable, Sendable {
        let isSelf: Bool?
        enum CodingKeys: String, CodingKey { case isSelf = "self" }
    }

    struct Time: Decodable, Sendable {
        let dateTime: String?
        let date: String?
        var value: Date? { dateTime.flatMap(GoogleDate.parse) }
    }

    struct Attendee: Decodable, Sendable {
        let email: String?
        let responseStatus: String?
        let isSelf: Bool?
        let organizer: Bool?

        enum CodingKeys: String, CodingKey {
            case email, responseStatus, organizer
            case isSelf = "self"
        }
    }
}

enum GoogleDate {
    static func parse(_ string: String) -> Date? {
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let date = plain.date(from: string) { return date }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: string)
    }

    static func string(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter.string(from: date)
    }
}

private struct CalendarListPage: Decodable {
    struct Item: Decodable {
        let id: String?
        let summary: String?
        let primary: Bool?
        let backgroundColor: String?
        let selected: Bool?
    }

    let items: [Item]?
    let nextPageToken: String?
}

struct CalendarEvents: Sendable {
    var items: [GCalEvent] = []
    var timeZone: String?
}

private struct EventPage: Decodable {
    let timeZone: String?
    let items: [GCalEvent]?
    let nextPageToken: String?
}

private struct APIFailure: Decodable {
    struct Inner: Decodable {
        let message: String?
    }

    let error: Inner?
}

struct GCalCalendarInfo: Decodable, Sendable {
    let id: String
    let summary: String?
}

enum InvitationError: Error, LocalizedError {
    case unavailable, changed, permission, wrongAccount, unverified
    var errorDescription: String? {
        switch self {
        case .unavailable: "This invitation isn’t available on your primary calendar."
        case .changed: "The invitation changed. Refresh the agenda and review it again."
        case .permission: "Allow invitation responses for this Google account first."
        case .wrongAccount: "You chose a different Google account. No permissions were saved in NextUp."
        case .unverified: "Google didn’t confirm the response. Check Google Calendar before retrying."
        }
    }
}

struct GoogleCalendarAPI: Sendable {
    private static let pathAllowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))

    let accessToken: String
    let session: URLSession

    func calendar(id: String) async throws -> GCalCalendarInfo {
        let encoded = id.addingPercentEncoding(withAllowedCharacters: Self.pathAllowed) ?? id
        return try JSONDecoder().decode(GCalCalendarInfo.self, from: try await get("/calendars/\(encoded)", query: []))
    }

    func calendars(account: String) async throws -> [GCalCalendar] {
        var calendars: [GCalCalendar] = []
        var pageToken: String?
        repeat {
            var query = [
                URLQueryItem(name: "maxResults", value: "250"),
                URLQueryItem(name: "minAccessRole", value: "reader"),
                URLQueryItem(name: "showHidden", value: "false"),
            ]
            if let pageToken { query.append(URLQueryItem(name: "pageToken", value: pageToken)) }
            let page = try JSONDecoder().decode(CalendarListPage.self, from: try await get("/users/me/calendarList", query: query))
            calendars += (page.items ?? []).compactMap { item in
                guard let id = item.id else { return nil }
                return GCalCalendar(
                    id: id,
                    account: account,
                    summary: item.summary ?? id,
                    backgroundColor: item.backgroundColor ?? "#9e9e9e",
                    isPrimary: item.primary ?? false,
                    isSelectedInGoogle: item.selected ?? false
                )
            }
            pageToken = page.nextPageToken
        } while pageToken != nil
        return calendars
    }

    func events(calendarID: String, from: Date, to: Date) async throws -> CalendarEvents {
        let encoded = calendarID.addingPercentEncoding(withAllowedCharacters: Self.pathAllowed) ?? calendarID
        let query = [
            URLQueryItem(name: "timeMin", value: GoogleDate.string(from)),
            URLQueryItem(name: "timeMax", value: GoogleDate.string(to)),
            URLQueryItem(name: "singleEvents", value: "true"),
            URLQueryItem(name: "orderBy", value: "startTime"),
            URLQueryItem(name: "maxResults", value: "250"),
        ]
        var events = CalendarEvents()
        var token: String?
        repeat {
            var parameters = query
            if let token { parameters.append(URLQueryItem(name: "pageToken", value: token)) }
            let page = try JSONDecoder().decode(EventPage.self, from: try await get("/calendars/\(encoded)/events", query: parameters))
            events.timeZone = page.timeZone ?? events.timeZone
            events.items += page.items ?? []
            token = page.nextPageToken
        } while token != nil
        return events
    }

    /// Fetch the exact occurrence from the authenticated user's own primary
    /// calendar. Never patch the organizer's copy or replace the guest list.
    func respond(to meeting: Meeting, with response: RSVP) async throws {
        guard response != .needsAction, let access = meeting.access,
              let email = access.replyAddress, !access.eventID.isEmpty,
              access.eventID.wholeMatch(of: /[a-zA-Z0-9_-]+/) != nil else { throw InvitationError.unavailable }
        let path = "/calendars/primary/events/" + access.eventID
        let current = try JSONDecoder().decode(GCalEvent.self, from: try await get(path, query: []))
        let title = current.summary?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard current.id == access.eventID, current.replyAddress == email,
              current.start?.value == meeting.start, current.end?.value == meeting.end,
              meeting.title == (title.isEmpty ? "Busy" : title),
              current.invitationID == meeting.invitationID, let etag = current.etag, !etag.isEmpty,
              let own = current.attendees?.first(where: { $0.isSelf == true }) else {
            throw InvitationError.changed
        }
        if own.responseStatus == response.rawValue { return }
        guard (own.responseStatus ?? "needsAction") == meeting.response?.rawValue else { throw InvitationError.changed }
        var request = URLRequest(url: URL(string: "https://www.googleapis.com/calendar/v3" + path)!)
        request.httpMethod = "PATCH"
        request.setValue(etag, forHTTPHeaderField: "If-Match")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "attendeesOmitted": true,
            "attendees": [["email": email, "responseStatus": response.rawValue]]
        ])
        try Task.checkCancellation()
        let data: Data
        do { data = try await send(request) }
        catch OAuthError.api(412, _) { throw InvitationError.changed }
        guard let updated = try? JSONDecoder().decode(GCalEvent.self, from: data),
              updated.id == access.eventID,
              updated.attendees?.contains(where: {
                  $0.isSelf == true && $0.email == email && $0.responseStatus == response.rawValue
              }) == true else { throw InvitationError.unverified }
    }

    private func get(_ path: String, query: [URLQueryItem]) async throws -> Data {
        var components = URLComponents(string: "https://www.googleapis.com/calendar/v3")!
        components.percentEncodedPath = "/calendar/v3" + path
        components.queryItems = query
        return try await send(URLRequest(url: components.url!))
    }

    private func send(_ original: URLRequest) async throws -> Data {
        var request = original
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let failure = try? JSONDecoder().decode(APIFailure.self, from: data)
            throw OAuthError.api(status, failure?.error?.message ?? "HTTP \(status)")
        }
        return data
    }
}
