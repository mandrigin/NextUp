import Foundation

enum MeetingLoader {
    static let horizon: TimeInterval = 24 * 3600

    static func load(sessions: [GoogleAccountSession], calendars: [GCalCalendar], selected: Set<String>, from: Date, to: Date) async -> MeetingLoadResult {
        let wanted = calendars.filter { selected.contains($0.id) }
        return await withTaskGroup(of: (GCalCalendar, Result<[Meeting], Error>).self) { group in
            for calendar in wanted {
                guard let session = sessions.first(where: { $0.account == calendar.account }) else { continue }
                group.addTask {
                    do {
                        let events = try await session.events(calendarID: calendar.id, from: from, to: to)
                        return (calendar, .success(events.compactMap { $0.meeting(in: calendar) }))
                    } catch {
                        return (calendar, .failure(error))
                    }
                }
            }
            var result = MeetingLoadResult()
            for await (calendar, outcome) in group {
                switch outcome {
                case .success(let meetings):
                    result.successful[CalendarKey(calendar)] = meetings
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

    static func merge(_ meetings: [Meeting]) -> [Meeting] {
        var seen = Set<String>()
        var unique: [Meeting] = []
        for meeting in meetings.sorted(by: { ($0.start, $0.end, $0.title, $0.account, $0.id) < ($1.start, $1.end, $1.title, $1.account, $1.id) }) {
            let key = "\(meeting.title.lowercased())|\(meeting.start.timeIntervalSince1970)|\(meeting.end.timeIntervalSince1970)"
            if seen.insert(key).inserted { unique.append(meeting) }
        }
        return unique
    }
}

extension GCalEvent {
    func meeting(in calendar: GCalCalendar) -> Meeting? {
        guard status != "cancelled" else { return nil }
        guard let start = start?.value, let end = end?.value, end > start else { return nil }
        guard transparency != "transparent" else { return nil }
        guard eventType != "workingLocation" else { return nil }
        if let me = attendees?.first(where: { $0.isSelf == true }), me.responseStatus == "declined" { return nil }
        let title = summary?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return Meeting(
            id: "\(calendar.id)/\(id)",
            title: title.isEmpty ? "Busy" : title,
            start: start,
            end: end,
            calendarName: calendar.summary,
            calendarColor: calendar.backgroundColor,
            account: calendar.account
        )
    }
}
