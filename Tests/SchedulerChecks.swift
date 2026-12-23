import Foundation

@MainActor
func schedulerChecks() async throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "Europe/Zurich")!
    let now = GoogleDate.parse("2026-12-22T09:10:01+01:00")!
    let day = cal.startOfDay(for: now)
    func at(_ h: Int, _ m: Int = 0) -> Date { day.addingTimeInterval(Double((h * 60 + m) * 60)) }
    func parse(_ s: String) -> CallRequest? {
        var chat = CallConversation()
        guard case .search(let request) = chat.receive(s, now: now, calendar: cal) else { return nil }
        return request
    }
    let privateQuestion = "When tomorrow afternoon is a good time for a 20 min call with SECRET client alice@example.org?"
    let request = parse(privateQuestion)
    check(request == CallRequest(day: at(24), minutes: 20, startMinute: 720),
          "extract a day, duration and time of day on device")
    check(parse("30-minute call Friday morning") == CallRequest(day: at(72), minutes: 30, endMinute: 720),
          "weekday shortcut and morning window")
    check(parse("When on December 24th is a good time for a 20 min call?")?.day == at(48) &&
          parse("30 min on 3 Jan")?.day == at(288) && parse("03.01.2027 for 20 min")?.day == at(288),
          "named dates, year rollover and day.month.year shortcuts")
    check(parse("2027-01-03 for 45 min")?.day == at(288) &&
          parse("2027-02-31 for 20 min") == nil && parse("call today") == nil &&
          parse("2026-01-01 20 min") == nil && parse("999 min tomorrow") == nil,
          "specific future dates parse before the coverage check and invalid questions fail locally")
    let spring = GoogleDate.parse("2027-03-28T00:00:00+01:00")!
    let dst = CallRequest(day: spring).window(now: now, calendar: cal)
    check(dst?.start == GoogleDate.parse("2027-03-28T09:00:00+02:00") &&
          dst?.end == GoogleDate.parse("2027-03-28T17:00:00+02:00"), "search by local clock on DST changes")
    check(CallRequest(day: day, startMinute: 1080, endMinute: 480).window(now: now, calendar: cal) == nil &&
          CallRequest(day: day).window(now: at(16, 45), calendar: cal) == nil,
          "reject reversed windows and insufficient remaining time")
    let window = CallRequest(day: day).window(now: now, calendar: cal)!
    var chat = CallConversation()
    func say(_ text: String) -> CallConversation.Turn { chat.receive(text, now: now, calendar: cal) }
    if case .reply = say("Find a time tomorrow") { check(true, "ask for the missing duration") }
    else { check(false, "ask for the missing duration") }
    check(say("20 minutes") == .search(CallRequest(day: at(24))), "day from prior chat turn")
    check(say("How about Friday?") == .search(CallRequest(day: at(72))), "change only the day")
    check(say("after 2:30 pm") == .search(CallRequest(day: at(72), startMinute: 870)), "after a precise time")
    check(say("make it 45") == .search(CallRequest(day: at(72), minutes: 45, startMinute: 870)),
          "keep the window and change the duration")
    chat.best = DateInterval(start: at(87), duration: 2700)
    check(say("later please") == .search(CallRequest(day: at(72), minutes: 45, startMinute: 945)),
          "later starts after the last recommended slot")
    check(say("how about the morning?") == .search(CallRequest(day: at(72), minutes: 45, endMinute: 720)),
          "a different time of day replaces the window")
    chat.best = DateInterval(start: at(83), duration: 2700)
    check(say("earlier") == .search(CallRequest(day: at(72), minutes: 45, endMinute: 660)),
          "earlier ends before the recommended start")
    check(say("what about 10:15?") == .search(CallRequest(day: at(72), minutes: 45, startMinute: 615, endMinute: 660)),
          "check a specific time")
    check(say("between 9 and 11:30") == .search(CallRequest(day: at(72), minutes: 45, endMinute: 690)),
          "set a specific time range")
    check(parse("half an hour tomorrow after lunch") == CallRequest(day: at(24), minutes: 30, startMinute: 780),
          "natural durations and after lunch")
    check(parse("tomorrow for 20 min at 25:40") == nil, "invalid clock time asks for clarification")
    check(say("When can we book a 20 minute call tomorrow?") == .search(CallRequest(day: at(24))),
          "a new question resets the earlier time filters")
    check(say("Can we make it 30 instead?") == .search(CallRequest(day: at(24), minutes: 30)),
          "change the length without repeating the day")
    let requestCount = MockURLProtocol.requests.count
    let openDay = AgendaAvailability(updated: .now, blocks: [])
    let thread = SchedulerChat()
    var lookups = 0
    thread.send("Tomorrow", provider: nil) { _ in lookups += 1; return openDay }
    check(!thread.searching && thread.turns.count == 1 && lookups == 0, "clarify locally before a lookup")
    thread.send("20 min with PRIVATE", provider: nil) { _ in lookups += 1; return openDay }
    check(lookups == 1 && thread.turns.last?.slots.count == 3 &&
          thread.turns.last?.prompt == nil, "local mode never builds a provider prompt")
    thread.send("Why?", provider: nil) { _ in lookups += 1; return openDay }
    check(lookups == 1 && thread.turns.last?.answer.contains("free") == true, "explain the first suggestion locally")
    thread.send("later", provider: .codex) { _ in openDay }
    check(thread.searching && thread.turns.last?.slots.isEmpty == true && thread.turns.last?.prompt?.contains("PRIVATE") == false,
          "AI chat skips local parsing and excludes prior local-only messages")
    thread.clear()
    await Task.yield()
    check(!thread.searching && thread.turns.isEmpty, "clearing an active chat discards pending replies")
    func options(_ busy: [DateInterval]) -> [CallSlot] {
        CallSlot.candidates(in: window, busy: busy, minutes: 20, now: now, calendar: cal)
    }
    let calls = [DateInterval(start: at(12), end: at(17, 15)), DateInterval(start: at(9), end: at(10, 7)),
                 DateInterval(start: at(10, 27), end: at(12)), DateInterval(start: at(9, 15), end: at(9, 45))]
    let exact = options(calls)
    check(exact.count == 1 && exact.first?.id == at(10, 7) && exact.first?.interval.end == at(10, 27),
          "nested and touching calls leave a single exact-fit slot")
    check(options([DateInterval(start: at(-3), end: at(25))]).isEmpty, "overnight and all-day busy blocks are honored")
    let slots = options([.init(start: at(11), end: at(13))])
    check(slots.count > 3 && slots.count <= 9 && slots.allSatisfy {
        $0.id >= now && $0.interval.duration == 1200 && $0.interval.end <= at(17) &&
        ($0.interval.end <= at(11) || $0.id >= at(13))
    }, "every suggestion fits inside the requested hours and avoids busy times")
    check(slots.allSatisfy { slot in slots.allSatisfy { $0 == slot || abs(slot.id.timeIntervalSince($0.id)) >= 1200 } },
          "offered slots do not overlap one another")
    let id = "alice@example.org"
    let primary = GCalCalendar(id: id, account: id, summary: "PRIVATE", backgroundColor: "#fff",
                               isPrimary: true, isSelectedInGoogle: true)
    let secondary = GCalCalendar(id: "work", account: id, summary: "work", backgroundColor: "#fff",
                                 isPrimary: false, isSelectedInGoogle: true)
    let key = "test.nextup.agenda." + UUID().uuidString
    let defaults = UserDefaults(suiteName: key)!
    defer { defaults.removePersistentDomain(forName: key) }
    var hidden = HiddenMeetings(defaults: defaults)
    hidden.hide("PRIVATE")
    let calendarIDs: Set<String> = [id, "work"]
    let stamp = Date.now.addingTimeInterval(-15)
    let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: stamp)!
    let availableDay = CallRequest(day: tomorrow, minutes: 15).window(now: stamp, calendar: .current)!
    func event(_ name: String, _ from: Int, _ to: Int) -> Meeting {
        Meeting(id: "sensitive-event-id", title: name, start: availableDay.start.addingTimeInterval(Double(from * 60)),
                end: availableDay.start.addingTimeInterval(Double(to * 60)), calendarName: "secret calendar",
                calendarColor: "blue", account: id, invitationID: name + "-invitation")
    }
    let setup = MeetingLoadResult(
        successful: [CalendarKey(primary): [event("Review", 0, 60)], CalendarKey(secondary): [event("PRIVATE", 120, 480)]],
        allDayBusy: [CalendarKey(primary): [], CalendarKey(secondary): []])
    var cache = AgendaCache()
    cache.calendars = [primary, secondary]
    cache.apply(setup, at: stamp, through: AgendaWeek.end(from: stamp))
    let saved = try JSONDecoder().decode(AgendaCache.self, from: JSONEncoder().encode(cache))
    func read(_ interval: DateInterval) throws -> AgendaAvailability {
        try saved.availability(in: interval, selected: calendarIDs, now: .now, hidden: hidden)
    }
    let question = "when can I chat tomorrow for 15 min conveniently"
    thread.send(question, provider: nil, availability: read)
    let result = thread.turns.last!
    check(result.slots.count == 3 && result.slots.allSatisfy {
        $0.id >= availableDay.start.addingTimeInterval(3600) && $0.interval.end <= availableDay.start.addingTimeInterval(7200)
        && $0.interval.duration == 900
    } && result.updated == stamp && result.answer.contains("Review") && !result.answer.contains("PRIVATE"),
          "15-minute request works from the local cache, counts hidden time and restores only visible names")
    check(result.prompt == nil, "Check only never sends agenda data")
    thread.send("earlier", provider: nil, availability: read)
    thread.send("2099-12-01 for 20 min", provider: nil, availability: read)
    check(thread.turns.last?.answer.contains("local agenda goes through") == true &&
          MockURLProtocol.requests.count == requestCount, "in-range and out-of-range chat turns make no calendar requests")
    var incomplete = cache
    incomplete.apply(MeetingLoadResult(successful: [CalendarKey(primary): []]), at: stamp)
    check((try? incomplete.availability(in: availableDay, selected: calendarIDs, now: .now, hidden: hidden)) == nil &&
          (try? saved.availability(in: availableDay, selected: [id, "missing"], now: .now, hidden: hidden)) == nil &&
          (try? saved.availability(in: availableDay, selected: calendarIDs, now: stamp.addingTimeInterval(86401), hidden: hidden)) == nil,
          "missing, old-format and expired snapshots are not mistaken for free time")
    let days = try JSONDecoder().decode([GCalEvent].self, from: Data(#"""
    [{"id":"all","start":{"date":"2026-12-22"},"end":{"date":"2026-12-23"}},
     {"id":"free","transparency":"transparent","start":{"date":"2026-12-23"},"end":{"date":"2026-12-24"}}]
    """#.utf8))
    var allDay = MeetingLoadResult()
    allDay.record(days, in: primary, timeZone: "Europe/Zurich")
    check(allDay.allDayBusy[CalendarKey(primary)] == [.init(start: at(0), end: at(24))] && allDay.meetings.isEmpty,
          "the local sync preserves opaque all-day blocks in calendar time without adding agenda rows")
    let data = try read(availableDay)
    var conversation = AIConversation()
    let message = "After REVIEW could we squeeze in a quarter of an hour? https://example.net/private alice@example.org +41 79 555 88 77 @alice PRIVATE sensitive-event-id"
    let terms: Set<String> = ["PRIVATE", "sensitive-event-id"]
    let input = try conversation.request(message, agenda: data, window: availableDay, now: stamp, calendar: .current, privateTerms: terms)
    let prompt = input.prompt
    let alias = prompt.firstMatch(of: /\[([0-9a-f]{64})\]/).map { String($0.1) } ?? ""
    let startStamp = AIConversation.formatter(.current).string(from: availableDay.start)
    let action = SchedulerReply.Action(kind: .accept, start: startStamp, hash: alias)
    let proposal = conversation.target(action, for: input, agenda: data, now: stamp, calendar: .current)
    check(proposal?.title == "Review" && proposal?.kind.proposal == .accepted && proposal?.start == availableDay.start,
          "an exact local title hash and time can propose an RSVP for user review")
    let ambiguous = AgendaAvailability(updated: stamp, blocks: data.blocks + data.blocks)
    let forged = SchedulerReply.Action(kind: .join, start: startStamp, hash: String(repeating: "0", count: 64))
    check(conversation.target(action, for: input, agenda: ambiguous, now: stamp, calendar: .current) == nil &&
          conversation.target(forged, for: input, agenda: data, now: stamp, calendar: .current) == nil &&
          conversation.target(action, for: input, agenda: data, now: availableDay.end, calendar: .current) == nil,
          "ambiguous, unknown and ended meetings cannot produce chat actions")
    check(alias.count == 64 && prompt.components(separatedBy: alias).count == 3 &&
          prompt.contains("a quarter of an hour") && !["REVIEW", "Review", "PRIVATE", "secret calendar", id, "@alice", "example.net", "555 88", "sensitive-event-id"].contains(where: prompt.contains),
          "known titles match agenda hashes and contact details, links, IDs and hidden titles stay out")
    let freeStart = AIConversation.formatter(.current).string(from: availableDay.start.addingTimeInterval(3600))
    let response = SchedulerReply(answer: "Try just after [\(alias)].", slots: [.init(start: freeStart, minutes: 15)])
    let rendered = conversation.accept(response, for: input)
    check(rendered.contains("Review") && !rendered.contains(alias), "restore title hashes locally in the model's answer")
    let follow = try conversation.request("Could we double that?", agenda: data, window: availableDay, now: stamp, calendar: .current, privateTerms: terms)
    check(follow.prompt.contains("a quarter of an hour") && follow.prompt.contains("Could we double that?") &&
          follow.prompt.contains(freeStart) && !follow.prompt.contains("Review") && !follow.prompt.contains("@alice"),
          "AI follow-ups include masked user and assistant history without local preimages")
    var other = AIConversation()
    let fresh = try other.request("Review", agenda: data, window: availableDay, now: stamp, calendar: .current, privateTerms: terms)
    check(!fresh.prompt.contains(alias) && !other.accept(response, for: fresh).contains("Review"), "new chats rotate keys and reject earlier aliases")
    let paste = "After CHECK‑IN at 10:30 on 2026-12-24, see meet.google.com/xyz-foo-bar and phone +1 (212) 555-1212. Meeting ID: 123 456 789. Codeword."
    let protected = try other.request(paste, agenda: data, window: availableDay, now: stamp, calendar: .current,
                                      privateTerms: ["Check-in"])
    // A random title hash can contain the sample area code. Check the actual message separately.
    let pastedLine = protected.prompt.components(separatedBy: "Current user message: ").last ?? ""
    check(!["CHECK", "google.com", "xyz-foo", "555-1212", "123 456"].contains(where: protected.prompt.contains)
          && !pastedLine.contains("212") && pastedLine.contains("10:30 on 2026-12-24"),
          "mask mixed pasted details and preserve scheduling dates and clocks")
    _ = other.accept(SchedulerReply(answer: "Try https://example.net/private", slots: []), for: protected)
    let maskedAgain = try other.request("Later?", agenda: data, window: availableDay, now: stamp, calendar: .current,
                                       privateTerms: ["Codeword"])
    check(!maskedAgain.prompt.contains("Codeword") && !maskedAgain.prompt.contains("example.net"),
          "recheck history for newly known titles and links before sending a follow-up")
    let approved = try response.validated(in: availableDay, agenda: data, now: stamp, calendar: .current)
    check(approved.first?.interval.duration == 900, "AI times are checked locally against the current calendar")
    for minutes in [-1, 120, 241, Int.max] {
        let invalid = SchedulerReply(answer: "no", slots: [.init(start: freeStart, minutes: minutes)])
        check((try? invalid.validated(in: availableDay, agenda: data, now: stamp, calendar: .current)) == nil,
              "reject invalid or conflicting model duration \(minutes)")
    }
    for bad in ["not a time", "2077-01-01 10:00", "2020-01-01 10:00", "2026-02-31 13:15"] {
        let invalid = SchedulerReply(answer: "no", slots: [.init(start: bad, minutes: 30)])
        check((try? invalid.validated(in: availableDay, agenda: data, now: stamp, calendar: .current)) == nil,
              "reject out-of-range or malformed times")
    }

    let ai = SchedulerChat { request, _ in
        if request.prompt.contains("double that") && request.prompt.contains("a quarter of an hour") {
            return SchedulerReply(answer: "Half an hour works.", slots: [.init(start: freeStart, minutes: 30)])
        }
        return SchedulerReply(answer: "Give yourself a little breathing room.", slots: response.slots)
    }
    ai.send(message, provider: .codex, privateTerms: terms, availability: read)
    while ai.searching { try await Task.sleep(for: .milliseconds(5)) }
    check(ai.turns.first?.answer.contains("breathing room") == true && ai.turns.first?.slots.count == 1, "conversational text bypasses the local grammar")
    ai.send("Could we double that?", provider: .codex, availability: read)
    while ai.searching { try await Task.sleep(for: .milliseconds(5)) }
    check(ai.turns.last?.slots.first?.interval.duration == 1800, "AI interprets a follow-up in context")
    ai.send("Hello", provider: .pi, availability: read)
    check(ai.turns.last?.prompt?.contains("a quarter of an hour") == false, "provider changes reset masked history")
    ai.clear()
    check(MockURLProtocol.requests.count == requestCount, "AI chat uses only local agenda reads")
    let update = SchedulerChat { _, _ in response }
    var changed = false
    update.send("Does that still work?", provider: .codex) { _ in
        defer { changed = true }
        return changed ? AgendaAvailability(updated: .now, blocks: [.init(interval: availableDay, title: nil)]) : data
    }
    while update.searching { try await Task.sleep(for: .milliseconds(5)) }
    check(changed && update.turns.last?.slots.isEmpty == true && update.turns.last?.answer.contains("verify") == true,
          "a meeting added during inference invalidates the response before display")

    check(SchedulerProvider.codex.arguments.contains("gpt-6-luna") &&
          SchedulerProvider.codex.arguments.contains("--ephemeral") &&
          SchedulerProvider.pi.arguments.contains("--no-tools") && SchedulerProvider.pi.arguments.contains("--no-session"),
          "CLI settings select Luna and disable transcript storage")
    // Test the production transport against a local stub, without any AI or Google service.
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let stub = directory.appendingPathComponent("fake-cli")
    func install(_ command: String) throws {
        try ("#!/bin/sh\n" + command + "\n").write(to: stub, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: stub.path)
    }
    try install("""
    test "$(/bin/cat)" = "\(prompt.replacingOccurrences(of: "\"", with: "\\\""))" || exit 1
    test -z "$NEXTUP_PRIVATE_TEST" || exit 1
    test -z "$(/bin/ls -A)" || exit 1
    printf '{"answer":"Which day?","slots":[]}'
    """)
    setenv("NEXTUP_PRIVATE_TEST", "SECRET", 1)
    defer { unsetenv("NEXTUP_PRIVATE_TEST") }
    for provider in SchedulerProvider.allCases {
        let order = try await SchedulerCLI.run(input, provider: provider, executable: stub)
        check(order.answer == "Which day?", "\(provider.name) receives only the safe stdin prompt in a clean directory and environment")
    }
    try install("exec /bin/sleep 5")
    do {
        _ = try await SchedulerCLI.run(input, provider: .codex, executable: stub, timeout: .milliseconds(50))
        check(false, "AI chat must time out")
    } catch SchedulerCLI.Failure.timeout { check(true, "slow chat request is stopped") }
}
