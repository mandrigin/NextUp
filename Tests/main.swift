import Foundation
import CoreGraphics

var failures = 0

@MainActor
func check(_ condition: Bool, _ name: String, detail: String = "") {
    if condition {
        print("ok    \(name)")
    } else {
        failures += 1
        print("FAIL  \(name) \(detail)")
    }
}

final class Counter: @unchecked Sendable { var n = 0 }

final class MockURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) -> (Int, Data))?
    nonisolated(unsafe) static var requests: [URLRequest] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        var request = request
        if let stream = request.httpBodyStream { request.httpBody = stream.readFully() }
        Self.requests.append(request)
        guard let handler = Self.handler, let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        let (status, data) = handler(request)
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

extension InputStream {
    func readFully() -> Data {
        open()
        defer { close() }
        var data = Data()
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 65536)
        defer { buffer.deallocate() }
        while hasBytesAvailable {
            let count = read(buffer, maxLength: 65536)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }
}

func mockSession() -> URLSession {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [MockURLProtocol.self]
    return URLSession(configuration: config)
}

let clientJSON = #"{"installed":{"client_id":"123.apps.googleusercontent.com","project_id":"p","auth_uri":"https://accounts.google.com/o/oauth2/v2/auth","token_uri":"https://oauth2.googleapis.com/token","auth_provider_x509_cert_url":"https://x","client_secret":"se+kr/et=","redirect_uris":["http://localhost"]}}"#
let client = try OAuthClient.parse(Data(clientJSON.utf8))
let auth = GoogleAuth(client: client, session: mockSession())
for replace in ["accounts.google.com", "oauth2.googleapis.com"] {
    let wrongHost = clientJSON.replacingOccurrences(of: replace, with: "example.invalid")
    check((try? OAuthClient.parse(Data(wrongHost.utf8))) == nil, "reject non-Google OAuth host replacing \(replace)")
}
let webClient = clientJSON.replacingOccurrences(of: "installed", with: "web")
check((try? OAuthClient.parse(Data(webClient.utf8))) == nil, "reject web clients")

// PKCE
let pkce = PKCE(verifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
check(pkce.challenge == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM", "PKCE RFC 7636 vector")
let generated = PKCE.generate()
check((43...128).contains(generated.verifier.count), "PKCE verifier length", detail: "\(generated.verifier.count)")
do {
    _ = try OAuthClient.parse(Data(#"{"type":"service_account","project_id":"p"}"#.utf8))
    check(false, "service account file rejected")
} catch {
    check(true, "service account file rejected")
}

// form encoding
let body = String(data: GoogleAuth.formBody(["a": "x+y/z=", "code": "4/0Ab5+x"]), encoding: .utf8)!
check(body == "a=x%2By%2Fz%3D&code=4%2F0Ab5%2Bx", "form body encoding", detail: body)

// authorization URL
let authURL = auth.authorizationURL(redirectURI: "http://127.0.0.1:45678", state: "st", pkce: pkce)
let items = URLComponents(url: authURL, resolvingAgainstBaseURL: false)!.queryItems!
func q(_ name: String) -> String? { items.first { $0.name == name }?.value }
check(
    authURL.host == "accounts.google.com" && q("redirect_uri") == "http://127.0.0.1:45678" && q("code_challenge") == pkce.challenge
        && q("code_challenge_method") == "S256" && q("access_type") == "offline" && q("state") == "st"
        && q("scope") == GoogleAuth.calendarScope && (q("prompt") ?? "").contains("consent"),
    "authorization URL", detail: authURL.absoluteString
)

// loopback listener
do {
    let listener = LoopbackRedirectListener(expectedState: "good")
    try await listener.start()
    check(listener.redirectURI.hasPrefix("http://127.0.0.1:"), "redirect uri", detail: listener.redirectURI)
    let port = listener.port
    let lsof = Process()
    lsof.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
    lsof.arguments = ["-nP", "-iTCP:\(port)", "-sTCP:LISTEN"]
    let pipe = Pipe()
    lsof.standardOutput = pipe
    try? lsof.run()
    lsof.waitUntilExit()
    let lsofOut = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    check(lsofOut.contains("127.0.0.1:\(port)") && !lsofOut.contains("*:\(port)"), "listener bound to 127.0.0.1 only", detail: lsofOut)

    let waiter = Task { try await listener.waitForResult(timeout: 30) }
    try await Task.sleep(for: .milliseconds(300))
    let (_, badResponse) = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:\(port)/?state=bad&code=nope")!)
    check((badResponse as? HTTPURLResponse)?.statusCode == 400, "bad state -> 400")
    try await Task.sleep(for: .milliseconds(300))
    let (good, goodResponse) = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:\(port)/?state=good&code=abc%2Fdef&scope=cal")!)
    check((goodResponse as? HTTPURLResponse)?.statusCode == 200 && (String(data: good, encoding: .utf8) ?? "").contains("signed in"), "good state -> 200 page")
    let result = try await waiter.value
    check(result == .code("abc/def"), "code delivered to waiter", detail: "\(result)")
} catch {
    check(false, "loopback code flow", detail: "\(error)")
}

do {
    let listener = LoopbackRedirectListener(expectedState: "s")
    try await listener.start()
    let waiter = Task { try await listener.waitForResult(timeout: 30) }
    try await Task.sleep(for: .milliseconds(200))
    _ = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:\(listener.port)/?state=s&error=access_denied&error_description=User+denied")!)
    let result = try await waiter.value
    check(result == .error("access_denied — User denied"), "error callback", detail: "\(result)")
} catch {
    check(false, "loopback error flow", detail: "\(error)")
}

do {
    let listener = LoopbackRedirectListener(expectedState: "t")
    try await listener.start()
    do {
        _ = try await listener.waitForResult(timeout: 1)
        check(false, "timeout")
    } catch OAuthError.timedOut {
        check(true, "timeout")
    }
} catch {
    check(false, "timeout", detail: "\(error)")
}

do {
    let listener = LoopbackRedirectListener(expectedState: "c")
    try await listener.start()
    let waiter = Task { try await listener.waitForResult(timeout: 30) }
    try await Task.sleep(for: .milliseconds(200))
    waiter.cancel()
    do {
        _ = try await waiter.value
        check(false, "cancel")
    } catch OAuthError.cancelled {
        check(true, "cancel -> OAuthError.cancelled")
    }
} catch {
    check(false, "cancel", detail: "\(error)")
}

// token exchange
MockURLProtocol.handler = { _ in
    (200, Data(#"{"access_token":"AT","expires_in":3599,"refresh_token":"RT","scope":"s","token_type":"Bearer"}"#.utf8))
}
MockURLProtocol.requests = []
let tokens = try await auth.exchangeCode("4/0Ab", redirectURI: "http://127.0.0.1:45678", pkce: pkce)
check(tokens.accessToken == "AT" && tokens.refreshToken == "RT" && tokens.expiresIn == 3599, "token exchange decode")
let tokenRequest = MockURLProtocol.requests.last!
let tokenBody = String(data: tokenRequest.httpBody ?? Data(), encoding: .utf8) ?? ""
check(
    tokenRequest.httpMethod == "POST" && tokenRequest.url?.absoluteString == "https://oauth2.googleapis.com/token"
        && (tokenRequest.value(forHTTPHeaderField: "Content-Type") ?? "").hasPrefix("application/x-www-form-urlencoded"),
    "token request shape"
)
check(
    tokenBody.contains("grant_type=authorization_code") && tokenBody.contains("code=4%2F0Ab") && tokenBody.contains("code_verifier=\(pkce.verifier)")
        && tokenBody.contains("redirect_uri=http%3A%2F%2F127.0.0.1%3A45678") && tokenBody.contains("client_secret=se%2Bkr%2Fet%3D")
        && tokenBody.contains("client_id=123.apps.googleusercontent.com"),
    "token request body", detail: tokenBody
)

MockURLProtocol.handler = { _ in (400, Data(#"{"error":"invalid_grant","error_description":"Bad Request"}"#.utf8)) }
do {
    _ = try await auth.exchangeCode("x", redirectURI: "r", pkce: pkce)
    check(false, "invalid_grant -> auth failure")
} catch let error as OAuthError {
    check(error.isAuthFailure, "invalid_grant -> auth failure", detail: error.localizedDescription)
}

// account session: 401 -> refresh -> retry, caching
let tokenCalls = Counter()
let eventsJSON = #"{"items":[{"id":"1","summary":"Weekly sync","status":"confirmed","start":{"dateTime":"2026-12-14T10:30:00+01:00"},"end":{"dateTime":"2026-12-14T11:00:00+01:00"},"attendees":[{"email":"me@example.com","responseStatus":"accepted","self":true}]},{"id":"2","summary":"Cancelled","status":"cancelled","start":{"dateTime":"2026-12-14T12:00:00+01:00"},"end":{"dateTime":"2026-12-14T12:30:00+01:00"}},{"id":"3","summary":"Declined","start":{"dateTime":"2026-12-14T13:00:00+01:00"},"end":{"dateTime":"2026-12-14T13:30:00+01:00"},"attendees":[{"email":"me@example.com","responseStatus":"declined","self":true}]},{"id":"4","summary":"Lunch block","transparency":"transparent","start":{"dateTime":"2026-12-14T13:00:00+01:00"},"end":{"dateTime":"2026-12-14T14:00:00+01:00"}},{"id":"5","summary":"All-day off","start":{"date":"2026-12-14"},"end":{"date":"2026-12-15"}},{"id":"6","summary":"Client call","eventType":"default","htmlLink":"https://x","start":{"dateTime":"2026-12-14T15:00:00+01:00"},"end":{"dateTime":"2026-12-14T15:45:00+01:00"}},{"id":"7","summary":"Working location: Home","eventType":"workingLocation","start":{"dateTime":"2026-12-14T09:00:00+01:00"},"end":{"dateTime":"2026-12-14T17:00:00+01:00"}},{"id":"8","summary":"Focus time","eventType":"focusTime","start":{"dateTime":"2026-12-14T16:00:00Z"},"end":{"dateTime":"2026-12-14T17:00:00Z"}},{"id":"9","summary":"","start":{"dateTime":"2026-12-14T18:00:00+01:00"},"end":{"dateTime":"2026-12-14T18:15:00+01:00"}}]}"#
MockURLProtocol.handler = { request in
    let url = request.url!
    if url.path.hasSuffix("/token") {
        tokenCalls.n += 1
        return (200, Data(#"{"access_token":"AT\#(tokenCalls.n)","expires_in":3599,"token_type":"Bearer"}"#.utf8))
    }
    if url.path.hasSuffix("/calendarList") {
        return (200, Data(##"{"items":[{"id":"me@example.com","summary":"Me","primary":true,"backgroundColor":"#9fc6e7","selected":true,"accessRole":"owner"},{"id":"team@group.calendar.google.com","summary":"Team","backgroundColor":"#fad165","accessRole":"reader","selected":false}],"nextSyncToken":"x"}"##.utf8))
    }
    if url.path.contains("/calendars/shared@group.calendar.google.com") && !url.path.contains("/events") {
        return (200, Data(#"{"id":"shared@group.calendar.google.com","summary":"Shared team"}"#.utf8))
    }
    if url.path.contains("/calendars/") && !url.path.contains("/events") {
        return (404, Data(#"{"error":{"code":404,"message":"Calendar not found","status":"NOT_FOUND"}}"#.utf8))
    }
    if url.path.contains("/events") {
        if request.value(forHTTPHeaderField: "Authorization") == "Bearer AT1" {
            return (401, Data(#"{"error":{"code":401,"message":"Invalid Credentials","status":"UNAUTHENTICATED"}}"#.utf8))
        }
        return (200, Data(eventsJSON.utf8))
    }
    return (404, Data())
}
let accountSession = GoogleAccountSession(account: "me@example.com", auth: auth, refreshToken: "RT")
let calendars = try await accountSession.calendars()
check(
    calendars.count == 2 && calendars[0].isPrimary && calendars[0].account == "me@example.com" && calendars[0].isSelectedInGoogle && !calendars[1].isSelectedInGoogle,
    "calendarList decode"
)
check(tokenCalls.n == 1, "one token refresh after calendarList")
let epoch = Date(timeIntervalSince1970: 0)
let far = Date(timeIntervalSince1970: 2_000_000_000)
let events = try await accountSession.events(calendarID: "#holiday@group.v.calendar.google.com", from: epoch, to: far).items
check(events.count == 9 && tokenCalls.n == 2, "401 -> refresh -> retry", detail: "\(events.count) events, \(tokenCalls.n) token calls")
let eventsRequest = MockURLProtocol.requests.last!
check(eventsRequest.url?.absoluteString.contains("/calendars/%23holiday%40group.v.calendar.google.com/events?") == true, "calendar id percent-encoded", detail: eventsRequest.url?.absoluteString ?? "")
let query = eventsRequest.url?.query ?? ""
check(query.contains("singleEvents=true") && query.contains("orderBy=startTime") && query.contains("timeMin=1970-01-01T00"), "events query", detail: query)
_ = try await accountSession.events(calendarID: "me@example.com", from: epoch, to: far)
check(tokenCalls.n == 2, "access token cached")

let from = GoogleDate.parse("2026-12-14T00:00:00+01:00")!
var zurich = Calendar(identifier: .gregorian)
zurich.timeZone = TimeZone(identifier: "Europe/Zurich")!
let to = AgendaWeek.end(from: from, calendar: zurich)
let loaded = await MeetingLoader.load(sessions: [accountSession], calendars: calendars, selected: Set(calendars.map(\.id)), from: from, to: to)
let weekQuery = URLComponents(url: MockURLProtocol.requests.last!.url!, resolvingAgainstBaseURL: false)!.queryItems!
check(weekQuery.contains(URLQueryItem(name: "timeMax", value: "2026-12-20T23:00:00Z")), "fetch through local midnight after day seven")
check(loaded.errors.isEmpty, "loader: no errors")
check(loaded.meetings.map(\.title) == ["Weekly sync", "Client call", "Focus time", "Busy"], "filtering + sorting + untitled -> Busy", detail: loaded.meetings.map(\.title).description)
check(loaded.meetings.count == 4, "dedupe across calendars")

check(GoogleDate.parse("2026-12-14T16:00:00Z")!.timeIntervalSince1970 == GoogleDate.parse("2026-12-14T17:00:00+01:00")!.timeIntervalSince1970, "date offsets")
check(GoogleDate.parse("2026-12-14T16:00:00.123Z") != nil, "date fractional seconds")
check(GoogleDate.string(epoch) == "1970-01-01T00:00:00Z", "date string")

let store = TokenStore(service: "com.mandrigin.NextUp.selftest.\(UUID().uuidString)")
try store.setRefreshToken("tok1", for: "a@example.com")
try store.setRefreshToken("tok2", for: "b@example.com")
check(store.accounts() == ["a@example.com", "b@example.com"], "keychain list")
try store.setRefreshToken("tok1-updated", for: "a@example.com")
check(store.refreshToken(for: "a@example.com") == "tok1-updated", "keychain update")
store.removeRefreshToken(for: "a@example.com")
store.removeRefreshToken(for: "b@example.com")
check(store.accounts().isEmpty, "keychain cleanup")

check(RelativeTime.duration(12) == "12 min" && RelativeTime.duration(80) == "1 h 20 min" && RelativeTime.duration(120) == "2 h", "durations")
let now = Date(timeIntervalSince1970: 1_800_000_000)
check(RelativeTime.until(now.addingTimeInterval(12 * 60 + 20), now: now) == "in 12 min", "relative until")

// calendar references
func ref(_ s: String) -> String? { CalendarReference.calendarID(from: s) }
check(ref("abc@group.calendar.google.com") == "abc@group.calendar.google.com", "ref: raw id")
check(ref("  #contacts@group.v.calendar.google.com ") == "#contacts@group.v.calendar.google.com", "ref: contacts id")
check(ref("https://calendar.google.com/calendar/u/0?cid=bWVAZXhhbXBsZS5jb20") == "me@example.com", "ref: cid base64")
check(ref("https://calendar.google.com/calendar/ical/abc%40group.calendar.google.com/public/basic.ics") == "abc@group.calendar.google.com", "ref: ical link")
check(ref("webcal://calendar.google.com/calendar/ical/abc@group.calendar.google.com/private-xyz/basic.ics") == "abc@group.calendar.google.com", "ref: webcal link")
check(ref("https://calendar.google.com/calendar/render?cid=abc%40group.calendar.google.com") == "abc@group.calendar.google.com", "ref: cid raw")
check(ref("hello world") == nil && ref("https://example.com/foo") == nil && ref("") == nil && ref("not-a-link") == nil, "ref: rejects junk")
let shared = try await accountSession.calendar(id: "shared@group.calendar.google.com")
check(shared.summary == "Shared team", "calendars.get decode")
do {
    _ = try await accountSession.calendar(id: "missing@group.calendar.google.com")
    check(false, "calendars.get 404 -> OAuthError.api(404)")
} catch OAuthError.api(404, _) {
    check(true, "calendars.get 404 -> OAuthError.api(404)")
}

import CoreAudio
let zero = now
func item(_ id: String, _ minutes: Int) -> Meeting {
    Meeting(id: id, title: id, start: zero.addingTimeInterval(Double(minutes * 60)),
            end: zero.addingTimeInterval(Double((minutes + 30) * 60)), calendarName: "Work",
            calendarColor: "#ffffff", account: calendars[0].account)
}
let active = item("active", -5)
let next = item("next", 12)
let later = item("later", 240)
let glance = Glance(meetings: [active, next, later], now: now)
check(glance.featured == next && glance.visible.count == 2, "upcoming priority and 4h boundary")
check(Glance(meetings: [later], now: now).featured == nil, "a later meeting keeps the four-hour window clear")
check(Glance(meetings: [later], now: now.addingTimeInterval(1)).featured == later, "meeting returns when it enters the window")
check(Glance(meetings: [active, next], now: next.start).featured == next, "feature just-started call")
check(Glance(meetings: [active], now: active.end).visible.isEmpty, "hide ended")

do {
    let suite = "NextUp.hidden-tests." + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    var hidden = HiddenMeetings(defaults: defaults)
    var recurring = item("Studio sync", 5)
    recurring.response = .needsAction
    let similar = item("Studio sync planning", 15)
    let otherCalendar = Meeting(id: "another", title: "STUDIO  SYNC", start: later.start, end: later.end,
                                calendarName: "Team", calendarColor: "#ffffff", account: "other@example.com")
    let schedule = [recurring, similar, otherCalendar]
    check(hidden.titles.isEmpty && hidden.visible(schedule) == schedule, "fresh installs have no hidden titles")
    hidden.hide("  Studio   sync  ")
    hidden.hide("studio SYNC")
    hidden.hide("\n\t")
    check(hidden.titles == ["Studio sync"] && hidden.contains("STUDIO\u{a0}Sync"),
          "normalize extra whitespace and case, reject blank and duplicate rules")
    var restored = HiddenMeetings(defaults: UserDefaults(suiteName: suite)!)
    let visible = restored.visible(schedule)
    check(visible == [similar], "hidden titles persist across restarts and accounts without hiding partial matches")
    check(Glance(meetings: visible, now: now).featured == similar &&
          DockState(meetings: visible, now: now, stale: true).countdown?.label == "15",
          "a hidden invitation cannot drive the countdown or cached Dock reading")
    restored.hide(similar.title)
    check(restored.visible(schedule).isEmpty, "multiple title rules can hide every meeting")
    restored.show("Studio sync")
    check(HiddenMeetings(defaults: defaults).visible(schedule) == [recurring, otherCalendar],
          "Show restores all matching occurrences from the same snapshot and preserves other rules")
}

// The scrollable agenda spans local dates while the spotlight and Dock stay at four hours.
do {
    let start = GoogleDate.parse("2026-03-28T00:10:00+01:00")!
    let end = GoogleDate.parse("2026-04-04T00:00:00+02:00")!
    func event(_ id: String, at date: Date, response: RSVP? = nil) -> Meeting {
        Meeting(id: id, title: id, start: date, end: date.addingTimeInterval(1800),
                calendarName: "Work", calendarColor: "#ffffff", account: calendars[0].account, response: response)
    }
    let ended = event("ended", at: start.addingTimeInterval(-1800))
    let overnight = event("overnight", at: start.addingTimeInterval(-1200))
    let featured = event("soon", at: start.addingTimeInterval(600))
    let afternoon = event("afternoon", at: start.addingTimeInterval(12 * 3600))
    let tomorrow = event("tomorrow", at: GoogleDate.parse("2026-03-29T23:30:00+02:00")!, response: .tentative)
    let declined = event("declined", at: start.addingTimeInterval(3 * 86400), response: .declined)
    let last = event("last", at: end.addingTimeInterval(-60))
    let outside = event("outside", at: end)
    let week = AgendaWeek(meetings: [ended, overnight, featured, afternoon, tomorrow, declined, last, outside],
                          now: start, calendar: zurich)
    let rows = week.days.map { $0.blocks.flatMap(\.meetings) }
    check(week.featured == featured && week.days[0].includesFeatured && rows[0] == [overnight, featured, afternoon],
          "keep live overnight calls and the adjacent featured call together under Today")
    check(week.days.count == 7 && Set(week.days.map(\.id)).count == 7 &&
          rows == [[overnight, featured, afternoon], [tomorrow], [], [], [], [], [last]],
          "group all seven dates, including empty days, and exclude declined and day eight")
    check(AgendaWeek.end(from: start, calendar: zurich) == end &&
          AgendaWeek.end(from: GoogleDate.parse("2026-10-24T19:00:00+02:00")!, calendar: zurich) ==
          GoogleDate.parse("2026-10-31T00:00:00+01:00")!, "local boundaries across both daylight saving changes")
    let future = AgendaWeek(meetings: [tomorrow, last], now: start, calendar: zurich)
    check(future.featured == nil && future.hasRows, "show upcoming agenda when the next four hours are clear")
    let rolled = AgendaWeek(meetings: [tomorrow, outside], now: zurich.startOfDay(for: tomorrow.start), calendar: zurich)
    check(rolled.days.first?.blocks.first?.meetings == [tomorrow] && rolled.days.last?.blocks.first?.meetings == [outside],
          "agenda rolls over at local midnight")
    let late = AgendaWeek(meetings: [tomorrow], now: tomorrow.start.addingTimeInterval(-3600), calendar: zurich)
    check(late.featured == tomorrow && !late.hasRows, "a single featured meeting needs no duplicate list")

    let second = event("second", at: featured.end)
    let third = event("third", at: second.end)
    let after = event("after", at: third.end.addingTimeInterval(15 * 60))
    let chain = AgendaWeek(meetings: [featured, second, third, after, tomorrow], now: start, calendar: zurich)
    let blocks = chain.days[0].blocks
    check(blocks.count == 2 && blocks[0].meetings == [featured, second, third] &&
          blocks[0].count == 3 && !blocks[0].overlaps && blocks[0].interval.duration == 90 * 60,
          "three consecutive calls including the spotlight form one back-to-back group")
    check(blocks.last?.freeBefore == DateInterval(start: third.end, end: after.start) &&
          chain.days[1].blocks.first?.freeBefore == nil, "show a precise break between groups, skip overnight gaps")
    let suite = "NextUp.gap-tests." + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    var hidden = HiddenMeetings(defaults: defaults)
    hidden.hide(second.title)
    let split = AgendaWeek(meetings: hidden.visible([featured, second, third]), now: start, calendar: zurich)
    check(split.days[0].blocks.count == 1 && split.days[0].blocks.first?.count == 1 &&
          split.days[0].blocks.first?.freeBefore == DateInterval(start: featured.end, end: third.start),
          "hiding a middle meeting splits a group and exposes the break")
    let shortBreak = event("short", at: featured.end.addingTimeInterval(30))
    let shortWeek = AgendaWeek(meetings: [featured, shortBreak], now: start, calendar: zurich)
    check(shortWeek.days[0].blocks.first?.freeBefore?.duration == 30,
          "keep even a sub-minute break after a standalone spotlight")
    let long = Meeting(id: "long", title: "long", start: featured.start, end: third.end,
                       calendarName: "Work", calendarColor: "#ffffff", account: calendars[0].account)
    let conflict = AgendaWeek(meetings: [long, second, after], now: start, calendar: zurich).days[0].blocks
    check(conflict.count == 2 && conflict[0].overlaps && conflict[0].interval.end == long.end &&
          conflict[1].freeBefore?.duration == 900, "a nested call never creates false free time")
    let midnight = event("midnight", at: tomorrow.end)
    let crossDay = AgendaWeek(meetings: [tomorrow, midnight], now: start, calendar: zurich)
    check(crossDay.days[1].blocks.first?.count == 2 && crossDay.days[2].blocks.first?.meetings == [midnight] &&
          crossDay.days[2].blocks.first?.freeBefore == nil, "preserve a continuous group across midnight under both dates")

    func call(_ id: String, _ beginning: Int, _ finish: Int) -> Meeting {
        Meeting(id: id, title: id, start: featured.start.addingTimeInterval(Double(beginning * 60)),
                end: featured.start.addingTimeInterval(Double(finish * 60)),
                calendarName: "Studio", calendarColor: "#ffffff", account: "test")
    }
    func layout(_ calls: [Meeting]) -> OverlapLayout {
        let week = AgendaWeek(meetings: calls, now: start, calendar: zurich)
        return OverlapLayout(block: week.days[0].blocks[0], rowHeight: 44)
    }
    let pair = layout([call("a", 0, 45), call("b", 15, 60)])
    check(pair.columns == 2 && pair.overlapDuration == 1800 &&
          pair.conflicts.first?.start == pair.cards[1].interval.start &&
          pair.conflicts.first?.end == pair.cards[0].interval.end,
          "offset calls have two columns and only the simultaneous minutes are marked")
    check(abs(pair.position(featured.start.addingTimeInterval(30 * 60)) - pair.height / 2) < 0.001,
          "current time is interpolated on the common axis")
    let nested = layout([call("outer", 0, 120), call("early", 0, 20), call("nested", 5, 15),
                         call("next", 20, 45), call("one minute", 60, 61), call("after", 120, 150)])
    check(nested.columns == 3 && nested.cards.map(\.column) == [0, 1, 2, 1, 1, 0] &&
          nested.cards.map(\.span) == [1, 1, 1, 2, 2, 3],
          "longest simultaneous start leads and free columns are reused and expanded")
    check(nested.conflicts.count == 2 && nested.overlapDuration == 46 * 60,
          "triple bookings count once and disjoint conflicts exclude the gap")
    check(nested.cards.allSatisfy {
        nested.position($0.interval.end) - nested.position($0.interval.start) >= 51.99
    }, "even a one-minute event has room for a title and clock")
    let labels = nested.labels(minimumSpacing: 22)
    check(labels.first?.y == 0 && labels.last?.y == nested.height &&
          zip(labels, labels.dropFirst()).allSatisfy { $1.y - $0.y >= 22 },
          "dense time labels have space without dropping either endpoint")
    let simultaneous = layout((0..<9).map { call("call \($0)", 0, 30) })
    check(simultaneous.columns == 9 && simultaneous.overlapDuration == 1800 &&
          Set(simultaneous.cards.map(\.column)).count == 9, "dense conflicts keep every meeting accessible")
    let overnightCall = Meeting(id: "cross", title: "cross", start: tomorrow.start,
                                end: tomorrow.end.addingTimeInterval(900), calendarName: "Studio",
                                calendarColor: "#fff", account: "test")
    let overnightWeek = AgendaWeek(meetings: [overnightCall, midnight], now: start, calendar: zurich)
    let before = overnightWeek.days[1].blocks[0]
    let afterMidnight = overnightWeek.days[2].blocks[0]
    let overnightLayout = OverlapLayout(block: afterMidnight, rowHeight: 44)
    check(before.id != afterMidnight.id && !before.overlaps && afterMidnight.overlaps &&
          overnightLayout.overlapDuration == 900 && afterMidnight.interval.start == midnight.start &&
          overnightLayout.cards.count == 2, "carry overnight meetings into the next day's conflict without duplicate group IDs")
}

func dock(_ meetings: [Meeting], at date: Date, stale: Bool = false) -> DockState {
    DockState(meetings: meetings, now: date, stale: stale)
}
let upcoming = dock([active, next, later], at: now)
check(upcoming.countdown?.label == "12" && upcoming.countdown?.live == false,
      "Dock follows the next call and drops the minutes suffix")
check(upcoming == dock([next], at: now.addingTimeInterval(15)), "Dock skips identical readings between ticks")
check(dock([item("hour", 60)], at: now).countdown?.label == "1H" &&
      dock([item("long", 125)], at: now).countdown?.label == "2H05", "Dock distinguishes hours from seconds")
check(dock([next], at: next.start.addingTimeInterval(-120)).countdown?.label == "2:00" &&
      dock([next], at: next.start.addingTimeInterval(-0.2)).countdown?.label == "0:01", "Dock shows seconds through the last instant")
let following = item("following", 45)
let justStarted = dock([next, following], at: next.start).countdown
check(justStarted?.live == true && justStarted?.label == "30",
      "Dock changes to time left at the start")
check(dock([next, following], at: next.start.addingTimeInterval(60)).countdown?.label == "32",
      "Dock follows the agenda when the first live minute ends")
check(dock([active], at: active.end.addingTimeInterval(-59)).countdown?.label == "0:59" &&
      dock([active], at: active.end).countdown == nil, "Dock counts down the end of a live call and clears")
var invitationInDock = next
invitationInDock.response = .tentative
let savedDock = dock([invitationInDock], at: now, stale: true)
check(DockFace(state: dock([invitationInDock], at: now), supply: .external).tone == .pending &&
      DockFace(state: savedDock, supply: .external).tone == .stale &&
      DockFace(state: dock([active], at: now), supply: .external).tone == .live,
      "Dock distinguishes pending, saved and live readings")
check(savedDock.stale && savedDock.countdown?.unconfirmed == true && savedDock.countdown?.label == "12",
      "Dock retains the saved countdown and marks unconfirmed invitations")
invitationInDock.response = .declined
let clearDock = dock([invitationInDock, later], at: now)
check(clearDock.countdown == nil && clearDock != dock([], at: now, stale: true),
      "Dock distinguishes a clear four-hour window from a sync failure")
check(clearDock.nextUpdate.map { dock([later], at: $0).countdown?.label == "4H" } == true &&
      dock([], at: now).nextUpdate == nil, "Dock wakes when the next meeting enters the window")
check(upcoming.nextUpdate.map { $0 > now.addingTimeInterval(30) && dock([next], at: $0).countdown?.label == "11" } == true,
      "Dock waits for the next rounded minute")
let twoMinutes = dock([next], at: next.start.addingTimeInterval(-125))
check(twoMinutes.nextUpdate.map { dock([next], at: $0).countdown?.label == "2:00" } == true &&
      dock([next], at: next.start.addingTimeInterval(-0.5)).nextUpdate == next.start,
      "Dock wakes at the seconds threshold and the call start")
check(dock([next, following], at: next.start.addingTimeInterval(55)).nextUpdate == next.start.addingTimeInterval(60),
      "Dock switches calls before the next rounded minute")

// Check the actual artwork at Dock size. A color change must work without a countdown tick.
func dockPixels(_ state: DockState, _ supply: PowerSupply) -> [UInt8] {
    let context = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 256,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.interpolationQuality = .high
    context.draw(DockFace(state: state, supply: supply).image()!, in: CGRect(x: 0, y: 0, width: 64, height: 64))
    return Array(UnsafeBufferPointer(start: context.data!.assumingMemoryBound(to: UInt8.self), count: 64 * 64 * 4))
}
do {
    let long = dock([item("long", 231)], at: now)
    let battery = dockPixels(long, .battery), plugged = dockPixels(long, .external), charging = dockPixels(long, .charging)
    let pixels = stride(from: 0, to: plugged.count, by: 4)
    let cyan = pixels.filter { plugged[$0] < 150 && plugged[$0 + 1] > 170 && plugged[$0 + 2] > 170 }
    check(long.countdown?.label == "3H51" && cyan.contains { $0 / 4 % 64 <= 3 } &&
          cyan.contains { $0 / 4 % 64 >= 60 } && cyan.contains { $0 / 256 <= 3 } && cyan.contains { $0 / 256 >= 60 },
          "curved cyan digits touch all four edges of the glass")
    check(plugged[3] == 0 && pixels.contains { plugged[$0] > 190 && plugged[$0 + 1] < 150 && plugged[$0 + 2] > 140 },
          "Dock has transparent corners and a contrasting pink H")
    check(cyan.contains { battery[$0 + 1] < 190 && plugged[$0 + 1] > 215 },
          "battery dims the digits even when the time is unchanged")
    func hasBolt(_ image: [UInt8]) -> Bool {
        pixels.contains { image[$0] > 200 && image[$0 + 1] > 170 && image[$0 + 2] < 110 }
    }
    check(hasBolt(charging) && !hasBolt(plugged) && !hasBolt(battery) && hasBolt(dockPixels(clearDock, .charging)),
          "bolt appears only during active charging, including when clear")
}
check(RelativeTime.countdown(to: now.addingTimeInterval(7.9), now: now) == "0:08", "no zero-minute countdown")
func intensity(_ seconds: Double) -> Double {
    Glance.intensity(secondsToStart: seconds, leadMinutes: 30, faint: false)
}
check(intensity(2000) == 0 && intensity(1800) == 0, "black outside lead time")
check(intensity(900) == 0.5 && intensity(0) == 1 && intensity(-60) == 0, "brightness at midpoint, start and fade")
check((1...1800).allSatisfy { intensity(Double($0)) < intensity(Double($0 - 1)) }, "every second brighter")
func invitation(_ attendees: String, day: Int = 14, free: Bool = false, id: String = "sync") throws -> GCalEvent {
    let json = """
    {"id":"\(id)","iCalUID":"series@example.com","summary":"Studio review","status":"confirmed",
     "transparency":"\(free ? "transparent" : "opaque")",
     "start":{"dateTime":"2026-12-\(day)T12:00:00Z"},"end":{"dateTime":"2026-12-\(day)T13:00:00Z"},
     "attendees":[\(attendees)]}
    """
    return try JSONDecoder().decode(GCalEvent.self, from: Data(json.utf8))
}
let sharedOwner = #"{"self":true,"email":"other@example.com","responseStatus":"accepted"}"#
let refused = try invitation(sharedOwner + #",{"email":"ME@example.com","responseStatus":"declined"}"#, free: true)
let unanswered = try invitation(#"{"self":true,"responseStatus":"needsAction"}"#)
let maybe = try invitation(#"{"email":"me@example.com","responseStatus":"tentative"}"#, free: true)
let yes = try invitation(#"{"self":true,"responseStatus":"accepted"}"#)
let otherDeclined = try invitation(#"{"self":true,"email":"other@example.com","responseStatus":"declined"}"#)
let sharedCopy = try invitation(sharedOwner, id: "shared")
let nextInstance = try invitation(sharedOwner, day: 15)
check(refused.response(in: calendars[1]) == .declined, "my reply on a shared calendar wins over the calendar owner")
check(otherDeclined.response(in: calendars[1]) == nil, "another person's decline is not my decline")
let alternate = try invitation(#"{"email":"another@example.com","responseStatus":"declined"}"#)
check(alternate.response(in: calendars[1], accounts: ["another@example.com"]) == .declined, "shared calendar checks linked accounts")
check(unanswered.response(in: calendars[0]) == .needsAction, "confirmed event with no personal answer needs a reply")
check(sharedCopy.response(in: calendars[1]) == nil, "no personal attendee entry leaves a shared event normal")
var responses = MeetingLoadResult()
responses.record([refused], in: calendars[0])
responses.record([sharedCopy, nextInstance], in: calendars[1])
check(responses.meetings.count == 1 && responses.meetings.first?.start == nextInstance.start?.value, "decline suppresses a duplicate but not the whole series")
responses.record([unanswered], in: calendars[0])
check(responses.meetings.first?.response == .needsAction && responses.meetings.first?.unconfirmed == true, "unanswered beats unknown shared copy")
responses.record([maybe], in: calendars[0])
check(responses.meetings.first?.response == .tentative && responses.meetings.first?.unconfirmed == true, "tentative RSVP is outlined even when marked free")
responses.record([yes], in: calendars[0])
check(responses.meetings.first?.response == .accepted && responses.meetings.first?.unconfirmed == false, "accepting restores solid digits")
var saved = AgendaCache(calendars: calendars)
saved.apply(responses, at: now)
var partial = MeetingLoadResult()
partial.record([refused], in: calendars[1])
saved.apply(partial, at: now.addingTimeInterval(10))
check(saved.meetings.isEmpty, "decline hides old accepted copy on offline primary")
let savedAgain = try JSONDecoder().decode(AgendaCache.self, from: JSONEncoder().encode(saved))
check(savedAgain.meetings.isEmpty, "declined copy stays hidden after restart")
var revised = MeetingLoadResult()
revised.record([maybe], in: calendars[0])
saved.apply(revised, at: now.addingTimeInterval(20))
check(saved.meetings.first?.response == .tentative, "newer tentative RSVP replaces stale rejection")
let reloaded = try JSONDecoder().decode(AgendaCache.self, from: JSONEncoder().encode(saved))
check(reloaded.meetings.first?.unconfirmed == true, "pending response survives a failed sync and restart")
var pending = item("pending", 60)
pending.response = .needsAction
let reminder = Glance(meetings: [next, pending], now: now)
check(reminder.featured == next && reminder.pendingReminder(at: now, leadMinutes: 30) == pending, "later reply prompt keeps the next meeting in place")
pending.response = .declined
check(Glance(meetings: [pending], now: now).visible.isEmpty, "no declined item can appear in the agenda")
func inviteLight(_ minutes: Double, lead: Int = 30) -> Double {
    Glance.intensity(secondsToStart: minutes * 60, leadMinutes: lead, faint: false, unconfirmed: true)
}
check(inviteLight(90) == 0 && inviteLight(60) == 0.5 && inviteLight(30) == 1 && inviteLight(15) == 1, "unconfirmed fades in one hour earlier")
check(inviteLight(90, lead: 60) == 0.5 && inviteLight(5, lead: 5) == 1, "early brightness follows configured lead time")
check(inviteLight(-1) == 0 && inviteLight(0) == 1, "unconfirmed keeps normal post-start fade")
var detector = MotionDetector()
let grid = [Int](repeating: 90, count: 100)
check(!detector.observe(grid, threshold: 22), "motion baseline")
check(!detector.observe(grid.map { $0 + 40 }, threshold: 22), "ignore uniform exposure")
var changed = grid
for index in 0..<12 { changed[index] = 180 }
check(!detector.observe(changed, threshold: 22) && detector.observe(grid, threshold: 22), "two changes trigger motion")
var cache = AgendaCache(calendars: calendars)
let primary = CalendarKey(calendars[0])
let secondary = CalendarKey(calendars[1])
cache.apply(MeetingLoadResult(successful: [primary: [active], secondary: [next]]), at: now)
cache.apply(MeetingLoadResult(), at: now.addingTimeInterval(10))
check(cache.meetings == [active, next] && cache.lastUpdated == now, "failed fetch keeps last good snapshot")
cache.apply(MeetingLoadResult(successful: [secondary: [later]]), at: now.addingTimeInterval(20))
check(cache.meetings == [active, later] && cache.lastUpdated == now, "partial sync updates only successful calendars")
let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try cache.save(to: path)
cache = AgendaCache.read(from: path)
check(cache.meetings == [active, later], "offline restart")
var expired = cache
expired.retain(accounts: [calendars[0].account], selected: [primary.id, secondary.id], now: now.addingTimeInterval(86420))
check(expired.snapshots.isEmpty, "the seven-day fetch does not extend the 24-hour offline cache lifetime")
let attributes = try FileManager.default.attributesOfItem(atPath: path.path)
check((attributes[.posixPermissions] as? Int) == 0o600, "private cache permissions")
cache.apply(MeetingLoadResult(successful: [primary: []]), at: now)
check(cache.meetings == [later], "successful empty calendar clears stale events")
cache.retain(accounts: [calendars[0].account], selected: [primary.id], now: now)
check(cache.meetings.isEmpty, "deselected calendar removed")
cache.retain(accounts: [], selected: [], now: now)
try cache.save(to: path)
check(!FileManager.default.fileExists(atPath: path.path), "sign out clears local snapshot")
final class TestAudio: AudioControls {
    var outputs: Set<UInt32> = [1, 2]
    var muted: [UInt32: UInt32] = [1: 0, 2: 1, 3: 0]
    var volume: UInt32 = Float(0.36).bitPattern
    func read(_ device: UInt32, _ selector: UInt32) -> UInt32? {
        if selector == kAudioDevicePropertyMute { return muted[device] }
        return device == 4 ? volume : nil
    }
    func write(_ device: UInt32, _ selector: UInt32, _ value: UInt32) -> Bool {
        if selector == kAudioDevicePropertyMute { muted[device] = value }
        else { volume = value }
        return true
    }
}
let devices = TestAudio()
var audio = LockAudio(hardware: devices)
check(audio.silence() && devices.muted[1] == 1, "lock mutes")
devices.outputs = [3, 4]
check(audio.silence() && devices.muted[3] == 1 && devices.volume == 0, "audio route change and volume fallback")
audio.restore()
check(devices.muted == [1: 0, 2: 1, 3: 0] && devices.volume == Float(0.36).bitPattern, "unlock preserves prior mute and volume")
devices.outputs = [5]
check(!audio.silence(), "unsupported output warning")
do {
    let suite = "NextUp.power-tests." + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    final class TestSource { var supply = PowerSupply.battery }
    let source = TestSource()
    @MainActor func makeKeeper() -> PowerKeeper {
        PowerKeeper(defaults: defaults, powerSource: { source.supply }, assertion: { enabled, id, _, _ in
            id = enabled ? 1 : 0
            return enabled
        })
    }
    let keeper = makeKeeper()
    keeper.showingAgenda = true
    check(!keeper.keepAwakeOnBattery && !keeper.systemHeld && !keeper.displayHeld &&
          keeper.status == "On battery · Normal sleep", "battery sleep prevention starts off")
    source.supply = .external
    keeper.update()
    check(keeper.supply == .external && keeper.systemHeld && keeper.displayHeld, "AC and dim holds display and system")
    source.supply = .charging
    keeper.update()
    check(keeper.supply == .charging && keeper.systemHeld && keeper.displayHeld, "charging keeps both AC assertions")
    source.supply = .external
    keeper.update()
    check(keeper.supply == .external && keeper.systemHeld && keeper.displayHeld, "charging can pause without unplugging")
    keeper.showingAgenda = false
    check(keeper.systemHeld && !keeper.displayHeld, "AC and lock keeps system awake only")
    source.supply = .battery
    keeper.update()
    check(!keeper.systemHeld && !keeper.displayHeld, "unplug releases both")
    keeper.keepAwakeOnBattery = true
    check(keeper.systemHeld && !keeper.displayHeld && keeper.status == "Awake on battery" &&
          keeper.supply == .battery, "battery checkbox takes effect immediately without changing the Dock power state")
    keeper.showingAgenda = true
    check(keeper.systemHeld && keeper.displayHeld, "battery opt-in also keeps the Guard Mode display awake")
    keeper.keepAwakeOnBattery = false
    check(!keeper.systemHeld && !keeper.displayHeld, "unchecking on battery releases both assertions immediately")
    source.supply = .external
    keeper.update()
    keeper.keepAwakeOnBattery = true
    check(keeper.systemHeld && keeper.displayHeld && keeper.status == "Awake on AC",
          "battery choice can be set while plugged in")
    source.supply = .battery
    keeper.update()
    check(keeper.systemHeld && keeper.displayHeld, "opt-in keeps both assertions on unplug in Guard Mode")
    keeper.showingAgenda = false
    check(keeper.systemHeld && !keeper.displayHeld, "leaving Guard Mode on battery lets the display sleep")
    keeper.stop()
    check(!keeper.systemHeld && !keeper.displayHeld, "stopping releases sleep prevention even when opted in")
    let restored = makeKeeper()
    restored.update()
    check(restored.keepAwakeOnBattery && restored.systemHeld && !restored.displayHeld, "battery opt-in survives relaunch")
    source.supply = .charging
    restored.keepAwakeOnBattery = false
    check(restored.systemHeld && !restored.displayHeld && !makeKeeper().keepAwakeOnBattery,
          "unchecking while charging saves the choice without affecting AC")
    restored.stop()
}

var hidden = LiveDismissals()
check(!hidden.dismiss(next, at: now), "future meeting cannot be dismissed")
check(!hidden.dismiss(active, at: active.end), "ended meeting cannot be dismissed")
check(hidden.dismiss(active, at: now), "dismiss live meeting")
hidden.prune([active, next], at: now.addingTimeInterval(10))
check(hidden.contains(active) && !hidden.contains(next), "refresh retains only dismissed occurrence")
check(!hidden.contains(item("active", 45)), "same ID rescheduled is visible")
hidden.undo()
check(!hidden.contains(active), "undo swipe")
var horizontal = MeetingSwipe()
check(horizontal.move(dx: -80, dy: 4) && horizontal.ready, "left swipe clears")
check(horizontal.move(dx: 60, dy: 1) && !horizontal.ready, "reversing cancels")
var right = MeetingSwipe()
check(right.move(dx: 73, dy: -5) && right.ready, "right swipe clears")
var vertical = MeetingSwipe()
check(!vertical.move(dx: 4, dy: 12) && !vertical.move(dx: 100, dy: 2) && !vertical.ready, "vertical scroll never dismisses")
var timer = IdleCountdown()
timer.dimNow(at: 10)
check(timer.remaining(at: 11, idle: 0.9, delay: 15) == 0, "dismiss bypasses idle timer")
check(timer.remaining(at: 12, idle: 0, delay: 15) == 15, "new movement wakes")
check(IdleCountdown.progress(remaining: 15, delay: 15) == 1 && IdleCountdown.progress(remaining: 14, delay: 15) != nil, "bar visible from the first frame")
check(IdleCountdown.progress(remaining: 60, delay: 120) == 0.5 && IdleCountdown.progress(remaining: 0, delay: 15) == nil, "bar scales to configured idle interval")
check(CounterReading(interval: 60).label == "1:00" && CounterReading(interval: 0.1).label == "0:01", "counter boundary and last second")
check(CounterReading(interval: 3600).label == "1 h" && CounterReading(interval: 4980).label == "1 h 23 min", "hours and minutes")
check(CounterReading(interval: 120.01).label == "2 min" && CounterReading(interval: 120).label == "2:00" && CounterReading(interval: 119).label == "1:59", "exact two minute switch")
check(CounterReading(interval: 1370).label == "23 min" && CounterReading(interval: 1389).label == "23 min", "stable minutes outside final two minutes")
check(CounterReading(interval: -1).label == "0:00", "counter clamps after start")
var room = AmbientLight()
check(room.rgb == nil && room.brightness == 0.55, "unknown room light uses 55% and standard digits")
room.update(lux: 0)
check(room.rgb == SIMD3(1, 0, 0) && room.brightness == 0.30, "dark room uses red and 30%")
room.update(lux: 500)
check(room.brightness > 0.3 && room.brightness < 0.8, "sudden lighting change smoothed")
for _ in 0..<8 { room.update(lux: 1200) }
check(room.rgb == SIMD3(1, 1, 1) && room.brightness == 0.80, "bright room uses white and 80%")
var peek = VibrationWake()
peek.trigger(at: 10, delay: 15)
check(peek.intensity(at: 11, scheduled: 0, light: room) == 0.8, "vibration raises idle display")
check(peek.intensity(at: 11, scheduled: 0.94, light: room) == 0.94, "near meeting exceeds wake cap")
check(peek.intensity(at: 25, scheduled: 0.28, light: room) == 0.28, "end of wake restores countdown")
peek.trigger(at: 30, delay: 5)
peek.trigger(at: 33, delay: 5)
check(peek.remaining(at: 36) == 2, "further footsteps extend configured delay")
room.update(lux: .nan)
room.update(lux: 50)
check(room.brightness == 0.55 && room.rgb == SIMD3(1, 0.675, 0), "midrange room yields warm digits and 55%")
room.update(lux: 51)
check(room.brightness == 0.55, "ignore minor changes in light")
for _ in 0..<8 { room.update(lux: 1) }
check(peek.intensity(at: 37, scheduled: 0.45, light: room) == 0.45, "dark room never dims countdown")
check(peek.intensity(at: 37, scheduled: 0, light: room) == 0.3, "dark wake minimum")
check(peek.intensity(at: 39, scheduled: 0, light: room) == 0, "no lingering light after wake")
var desk = VibrationDetector()
let quiet = SIMD3<Double>(0,0,1)
check(!desk.observe(quiet, at: 0) && !desk.observe(SIMD3(0,0,1.0021), at: 0.1), "reject measured room noise")
check(!desk.observe(SIMD3(0,0,1.006), at: 0.2) && !desk.observe(SIMD3(0,0,1.006), at: 0.23), "one soft bump and its echoes stay dark")
check(desk.observe(SIMD3(0,0,1.008), at: 0.65), "two footfalls trigger")
check(!desk.observe(SIMD3(0,0,1.07), at: 0.9), "cooldown avoids repeated triggers")
check(desk.observe(SIMD3(0.07,0,1), at: 2), "single firm desk tap works on a different axis")
check(!desk.observe(SIMD3(0,0,0), at: 4), "invalid acceleration ignored")
try await schedulerChecks()
try await invitationChecks(client)
print(failures == 0 ? "\nALL PASSED" : "\n\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
