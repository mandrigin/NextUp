import Foundation

enum MeetingLoader {
    static func load(sessions: [GoogleAccountSession], calendars: [GCalCalendar], selected: Set<String>, from: Date, to: Date) async -> MeetingLoadResult {
        let accounts = Set(sessions.map { $0.account.lowercased() })
        let wanted = calendars.filter { selected.contains($0.id) }
        return await withTaskGroup(of: (GCalCalendar, Result<CalendarEvents, Error>).self) { group in
            for calendar in wanted {
                guard let session = sessions.first(where: { $0.account == calendar.account }) else { continue }
                group.addTask {
                    do {
                        let events = try await session.events(calendarID: calendar.id, from: from, to: to)
                        return (calendar, .success(events))
                    } catch {
                        return (calendar, .failure(error))
                    }
                }
            }
            var result = MeetingLoadResult()
            for await (calendar, outcome) in group {
                switch outcome {
                case .success(let events):
                    result.record(events.items, in: calendar, accounts: accounts, timeZone: events.timeZone)
                case .failure(let error):
                    result.errors.append(AccountError(
                        account: calendar.account,
                        message: "\(calendar.summary): \(error.localizedDescription)",
                        isAuthFailure: (error as? OAuthError)?.isAuthFailure ?? false
                    ))
                }
            }
            return result
        }
    }

    static func merge(_ meetings: [Meeting], excluding declined: Set<String> = []) -> [Meeting] {
        var seen = Set<String>()
        var invitations = Set<String>()
        var unique: [Meeting] = []
        // Prefer a copy with an explicit reply over a shared copy with no RSVP.
        let ranked = meetings.sorted {
            func rank(_ event: Meeting) -> Int { event.response == .accepted ? 0 : (event.unconfirmed ? 1 : 2) }
            // A shared copy can show the same RSVP. Keep the actual invitee's copy.
            return ($0.canRespond ? 0 : 1, rank($0), $0.account, $0.id) <
                   ($1.canRespond ? 0 : 1, rank($1), $1.account, $1.id)
        }
        for meeting in ranked {
            guard meeting.response != .declined else { continue }
            if let id = meeting.invitationID {
                guard !declined.contains(id), invitations.insert(id).inserted else { continue }
            }
            let key = "\(meeting.title.lowercased())|\(meeting.start.timeIntervalSince1970)|\(meeting.end.timeIntervalSince1970)"
            if seen.insert(key).inserted { unique.append(meeting) }
        }
        return unique.sorted { ($0.start, $0.end, $0.title, $0.account, $0.id) < ($1.start, $1.end, $1.title, $1.account, $1.id) }
    }
}

extension MeetingLoadResult {
    mutating func record(_ events: [GCalEvent], in calendar: GCalCalendar, accounts: Set<String> = [],
                         timeZone: String? = nil) {
        var hidden = Set<String>()
        var days: [DateInterval] = []
        var complete = true
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.calendar = Calendar(identifier: .gregorian)
        day.timeZone = timeZone.flatMap(TimeZone.init(identifier:)) ?? .current
        day.dateFormat = "yyyy-MM-dd"
        let meetings = events.compactMap { event -> Meeting? in
            guard event.status != "cancelled", event.eventType != "workingLocation" else { return nil }
            let response = event.response(in: calendar, accounts: accounts)
            if response == .declined {
                // Suppress copies even if this calendar marks a declined event as free.
                if let key = event.invitationID { hidden.insert(key) }
                return nil
            }
            if event.transparency != "transparent" {
                if let first = event.start?.date, let last = event.end?.date {
                    // Google supplies an exclusive end date in the calendar's local time zone.
                    if let start = day.date(from: first), let end = day.date(from: last), start < end {
                        days.append(DateInterval(start: start, end: end))
                    } else { complete = false }
                    return nil
                }
                guard let start = event.start?.value, let end = event.end?.value, start <= end else {
                    complete = false
                    return nil
                }
            }
            return event.meeting(in: calendar, response: response)
        }
        successful[CalendarKey(calendar)] = meetings
        allDayBusy[CalendarKey(calendar)] = complete ? days : nil
        declined[CalendarKey(calendar)] = hidden
    }
}

extension GCalEvent {
    // A recurring series shares an iCalUID. Only suppress the declined occurrence.
    var invitationID: String? {
        guard let date = originalStartTime?.value ?? start?.value else { return nil }
        return "\(iCalUID ?? id)|\(date.timeIntervalSince1970)"
    }

    func response(in calendar: GCalCalendar, accounts: Set<String> = []) -> RSVP? {
        // Google marks the calendar owner as "self", even on shared calendars.
        // A shared calendar may be read through a different signed-in account.
        let replies = attendees?.compactMap { person -> RSVP? in
            let address = person.email?.lowercased() ?? ""
            guard (calendar.isPrimary && person.isSelf == true) ||
                  address == calendar.account.lowercased() || accounts.contains(address) else { return nil }
            return person.responseStatus.flatMap(RSVP.init(rawValue:)) ?? .needsAction
        } ?? []
        if replies.contains(.declined) { return .declined }
        if replies.contains(.accepted) { return .accepted }
        return replies.first
    }

    fileprivate func meeting(in calendar: GCalCalendar, response: RSVP?) -> Meeting? {
        guard status != "cancelled", eventType != "workingLocation", response != .declined else { return nil }
        guard let start = start?.value, let end = end?.value, end > start else { return nil }
        guard transparency != "transparent" || response?.label != nil else { return nil }
        let title = summary?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return Meeting(
            id: "\(calendar.id)/\(id)",
            title: title.isEmpty ? "Busy" : title,
            start: start,
            end: end,
            calendarName: calendar.summary,
            calendarColor: calendar.backgroundColor,
            account: calendar.account,
            response: response,
            invitationID: invitationID,
            access: MeetingAccess(eventID: id, replyAddress: calendar.isPrimary ? replyAddress : nil,
                                  join: conferenceURL, calendar: htmlLink.flatMap(MeetingLink.calendar))
        )
    }
}
