import Foundation

@MainActor
func invitationChecks(_ client: OAuthClient) async throws {
    let identity = "me+work@example.org"
    let primary = GCalCalendar(id: identity, account: identity, summary: "Studio", backgroundColor: "blue",
                               isPrimary: true, isSelectedInGoogle: true)
    let shared = GCalCalendar(id: "other", account: "another@example.org", summary: "Shared", backgroundColor: "green",
                              isPrimary: false, isSelectedInGoogle: true)
    let sample = #"""
    {"id":"demo_20300513T090000Z","recurringEventId":"demo","iCalUID":"invitation","etag":"\"v7\"",
     "summary":"Studio workshop","start":{"dateTime":"2030-05-13T09:00:00Z"},"end":{"dateTime":"2030-05-13T10:00:00Z"},
     "status":"confirmed","organizer":{"self":false},"attendees":[
        {"email":"me+work@example.org","self":true,"responseStatus":"needsAction"},
        {"email":"someone@example.org","responseStatus":"accepted"}],
     "conferenceData":{"entryPoints":[{"entryPointType":"phone","uri":"tel:1234"},
        {"entryPointType":"video","uri":"https://meet.google.com/abc-defg-hij?authuser=4&hs=123"}]},
     "description":"Notes https://us02web.zoom.us/j/987?pwd=hidden",
     "htmlLink":"https://www.google.com/calendar/event?eid=secret"}
    """#
    func decode(_ text: String) throws -> GCalEvent { try JSONDecoder().decode(GCalEvent.self, from: Data(text.utf8)) }
    let event = try decode(sample)
    var loaded = MeetingLoadResult()
    loaded.record([event], in: shared)
    let sharedCopy = loaded.meetings[0]
    check(!sharedCopy.canRespond, "no RSVP for a shared calendar owner's invitation")
    loaded.record([event], in: primary)
    let meeting = loaded.meetings[0]
    check(meeting.canRespond && meeting.account == identity && loaded.meetings.count == 1, "prefer personal invitation copy over shared calendar")
    let organizer = try decode(sample.replacingOccurrences(of: #""organizer":{"self":false}"#, with: #""organizer":{"self":true}"#))
    check(organizer.replyAddress == nil, "the organizer cannot reply to their own invitation")
    let encoded = try JSONEncoder().encode(meeting)
    let cached = try JSONDecoder().decode(Meeting.self, from: encoded)
    check(cached.access == nil && !String(decoding: encoded, as: UTF8.self).contains("meet.google.com"), "video links and passcodes stay out of the disk cache")
    let routed = MeetingLink.accountURL(meeting.access!.join!, account: identity)!
    let fields = URLComponents(url: routed, resolvingAgainstBaseURL: false)!.queryItems!
    check(fields.filter { $0.name == "authuser" }.map(\.value) == [identity] && fields.contains(.init(name: "hs", value: "123")) &&
          routed.absoluteString.contains("%2B"), "Meet uses the invited account, preserving other parameters")
    check(meeting.access?.calendar?.host == "www.google.com", "recognize Google Calendar event pages")
    let zoom = try decode(#"{"id":"z","location":"Join https://company.zoom.us/j/987?pwd=token&amp;x=2"}"#).conferenceURL!
    check(MeetingLink.accountURL(zoom, account: identity)?.absoluteString == "https://company.zoom.us/j/987?pwd=token&x=2",
          "Zoom keeps the passcode without receiving an account hint")
    let teams = try decode(#"{"id":"t","description":"<a href=\"https://teams.microsoft.com/l/meetup-join/test?key=X\">Join</a>"}"#)
    check(teams.conferenceURL?.host == "teams.microsoft.com" &&
          MeetingLink.conference("https://company.webex.com/meet/room") != nil, "Teams invitations and Webex rooms")
    for bad in ["http://meet.google.com/abc-defg-hij", "https://meet.google.com.evil.example/abc-defg-hij",
                "https://host@meet.google.com/abc-defg-hij", "javascript:alert(1)", "https://zoom.us/signin",
                "https://evilzoom.us/j/123", "https://example.net/personal"] {
        check(MeetingLink.conference(bad) == nil, "reject untrusted conference links")
    }
    let profiles = ChromeProfile.profiles(in: Data(#"""
    {"profile":{"info_cache":{"Default":{"name":"Personal","user_name":"personal@example.org"},
     "Profile 2":{"name":"Studio","user_name":"ME+work@example.org"},"../Test":{"name":"Invalid"}}}}
    """#.utf8))
    check(profiles.count == 2 && ChromeProfile.match(identity, among: profiles, selection: nil)?.id == "Profile 2" &&
          ChromeProfile.match(identity, among: profiles, selection: "Default")?.id == "Default",
          "match Chrome profile by account, with an explicit override")
    check(ChromeProfile.match(identity, among: profiles + profiles, selection: nil) == nil &&
          ChromeProfile.match("unknown", among: profiles, selection: nil) == nil &&
          ChromeProfile.match(identity, among: profiles, selection: "Profile 9") == nil, "never guess an ambiguous or missing Chrome profile")

    let auth = GoogleAuth(client: client, session: mockSession(), replyAccount: identity)
    let url = auth.authorizationURL(redirectURI: "http://127.0.0.1:8888/", state: "fake", pkce: .generate())
    let params = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
    check(params.contains(.init(name: "login_hint", value: identity)) &&
          params.contains(.init(name: "scope", value: GoogleAuth.calendarScope + " " + GoogleAuth.responseScope)),
          "write access is requested only for the chosen account's owned calendars")
    let original = MockURLProtocol.handler
    defer { MockURLProtocol.handler = original }
    let targetPath = "/calendar/v3/calendars/primary/events/demo_20300513T090000Z"
    let success = sample.replacingOccurrences(of: "needsAction", with: "accepted")
    func stub(scope: String, data: String, status: Int = 200) {
        MockURLProtocol.handler = { request in
            if request.url?.path.hasSuffix("/token") == true {
                return (200, Data(#"{"access_token":"fake","expires_in":3600,"scope":"\#(scope)"}"#.utf8))
            }
            guard request.url?.path == targetPath else { return (404, Data()) }
            if request.httpMethod == "GET" { return (200, Data(data.utf8)) }
            return (status, Data(success.utf8))
        }
    }
    stub(scope: GoogleAuth.calendarScope, data: sample)
    let readOnly = GoogleAccountSession(account: identity, auth: auth, refreshToken: "fake")
    do {
        try await readOnly.respond(to: meeting, with: .accepted)
        check(false, "read-only access must fail")
    } catch InvitationError.permission { check(true, "no RSVP with a read-only token") }
    stub(scope: GoogleAuth.responseScope, data: sample)
    let connected = GoogleAccountSession(account: identity, auth: auth, refreshToken: "fake")
    try await connected.respond(to: meeting, with: .accepted)
    let patch = MockURLProtocol.requests.last!
    let body = try JSONSerialization.jsonObject(with: patch.httpBody!) as! [String: Any]
    check(patch.httpMethod == "PATCH" && patch.url?.path == targetPath && patch.value(forHTTPHeaderField: "If-Match") == "\"v7\"" &&
          Set(body.keys) == ["attendeesOmitted", "attendees"] && body["attendeesOmitted"] as? Bool == true &&
          body["attendees"] as? [[String: String]] == [["email":identity, "responseStatus":"accepted"]],
          "conditional RSVP patches one occurrence and one attendee only")
    for response in [RSVP.declined, .tentative] {
        stub(scope: GoogleAuth.responseScope, data: sample, status: 412)
        do {
            try await connected.respond(to: meeting, with: response)
            check(false, "a changed event must reject the response")
        } catch InvitationError.changed {
            let payload = String(decoding: MockURLProtocol.requests.last!.httpBody!, as: UTF8.self)
            check(payload.contains(response.rawValue), "a conflicting \(response.action) response cannot overwrite a change")
        }
    }
    stub(scope: GoogleAuth.responseScope, data: sample.replacingOccurrences(of: "Studio workshop", with: "Different"))
    do {
        try await connected.respond(to: meeting, with: .declined)
        check(false, "changed title should fail")
    } catch InvitationError.changed { check(MockURLProtocol.requests.last?.httpMethod == "GET", "changed details stop before writing") }
    let wrong = GoogleAccountSession(account: "other@example.org", auth: auth, refreshToken: "fake")
    let count = MockURLProtocol.requests.count
    do {
        try await wrong.respond(to: meeting, with: .tentative)
        check(false, "wrong account should fail")
    } catch InvitationError.unavailable { check(count == MockURLProtocol.requests.count, "wrong account cannot initiate an RSVP") }
}
