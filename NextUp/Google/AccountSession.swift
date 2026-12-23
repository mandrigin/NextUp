import Foundation

actor GoogleAccountSession {
    let account: String
    private let auth: GoogleAuth
    private let refreshToken: String
    private var cachedToken: (value: String, expiresAt: Date)?
    private var responseAccess = false

    init(account: String, auth: GoogleAuth, refreshToken: String) {
        self.account = account
        self.auth = auth
        self.refreshToken = refreshToken
    }

    func calendars() async throws -> [GCalCalendar] {
        let account = account
        let session = auth.session
        return try await withToken { token in
            try await GoogleCalendarAPI(accessToken: token, session: session).calendars(account: account)
        }
    }

    func calendar(id: String) async throws -> GCalCalendarInfo {
        let session = auth.session
        return try await withToken { token in
            try await GoogleCalendarAPI(accessToken: token, session: session).calendar(id: id)
        }
    }

    func events(calendarID: String, from: Date, to: Date) async throws -> CalendarEvents {
        let session = auth.session
        return try await withToken { token in
            try await GoogleCalendarAPI(accessToken: token, session: session).events(calendarID: calendarID, from: from, to: to)
        }
    }

    func canRespond() async throws -> Bool {
        _ = try await accessToken()
        return responseAccess
    }

    func respond(to meeting: Meeting, with response: RSVP) async throws {
        guard account == meeting.account, meeting.canRespond, response != .needsAction else {
            throw InvitationError.unavailable
        }
        guard try await canRespond() else { throw InvitationError.permission }
        let session = auth.session
        try await withToken { token in
            try await GoogleCalendarAPI(accessToken: token, session: session).respond(to: meeting, with: response)
        }
    }

    private func withToken<T: Sendable>(_ body: @Sendable (String) async throws -> T) async throws -> T {
        let token = try await accessToken()
        do {
            return try await body(token)
        } catch OAuthError.api(401, _) {
            return try await body(try await accessToken(forceRefresh: true))
        }
    }

    private func accessToken(forceRefresh: Bool = false) async throws -> String {
        if !forceRefresh, let cachedToken, cachedToken.expiresAt > Date().addingTimeInterval(60) {
            return cachedToken.value
        }
        let tokens = try await auth.refreshToken(refreshToken)
        responseAccess = tokens.scope?.split(separator: " ").contains(Substring(GoogleAuth.responseScope)) == true
        cachedToken = (tokens.accessToken, Date().addingTimeInterval(TimeInterval(tokens.expiresIn)))
        return tokens.accessToken
    }
}
