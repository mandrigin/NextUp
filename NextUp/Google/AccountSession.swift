import Foundation

actor GoogleAccountSession {
    let account: String
    private let auth: GoogleAuth
    private let refreshToken: String
    private var cachedToken: (value: String, expiresAt: Date)?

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

    func events(calendarID: String, from: Date, to: Date) async throws -> [GCalEvent] {
        let session = auth.session
        return try await withToken { token in
            try await GoogleCalendarAPI(accessToken: token, session: session).events(calendarID: calendarID, from: from, to: to)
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
        cachedToken = (tokens.accessToken, Date().addingTimeInterval(TimeInterval(tokens.expiresIn)))
        return tokens.accessToken
    }
}
