import Foundation

struct GCalEvent: Decodable, Sendable {
    let id: String
    let iCalUID: String?
    let originalStartTime: Time?
    let summary: String?
    let status: String?
    let transparency: String?
    let eventType: String?
    let start: Time?
    let end: Time?
    let attendees: [Attendee]?

    struct Time: Decodable, Sendable {
        let dateTime: String?
        let date: String?
        var value: Date? { dateTime.flatMap(GoogleDate.parse) }
    }

    struct Attendee: Decodable, Sendable {
        let email: String?
        let responseStatus: String?
        let isSelf: Bool?

        enum CodingKeys: String, CodingKey {
            case email, responseStatus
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

private struct EventPage: Decodable {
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

    func events(calendarID: String, from: Date, to: Date) async throws -> [GCalEvent] {
        let encoded = calendarID.addingPercentEncoding(withAllowedCharacters: Self.pathAllowed) ?? calendarID
        let query = [
            URLQueryItem(name: "timeMin", value: GoogleDate.string(from)),
            URLQueryItem(name: "timeMax", value: GoogleDate.string(to)),
            URLQueryItem(name: "singleEvents", value: "true"),
            URLQueryItem(name: "orderBy", value: "startTime"),
            URLQueryItem(name: "maxResults", value: "250"),
        ]
        var events = [GCalEvent]()
        var token: String?
        repeat {
            var parameters = query
            if let token { parameters.append(URLQueryItem(name: "pageToken", value: token)) }
            let page = try JSONDecoder().decode(EventPage.self, from: try await get("/calendars/\(encoded)/events", query: parameters))
            events += page.items ?? []
            token = page.nextPageToken
        } while token != nil
        return events
    }

    private func get(_ path: String, query: [URLQueryItem]) async throws -> Data {
        var components = URLComponents(string: "https://www.googleapis.com/calendar/v3")!
        components.percentEncodedPath = "/calendar/v3" + path
        components.queryItems = query
        var request = URLRequest(url: components.url!)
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
