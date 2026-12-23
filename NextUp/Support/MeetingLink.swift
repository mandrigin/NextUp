import Foundation

enum MeetingLink {
    private static func secure(_ text: String) -> URL? {
        guard let url = URL(string: text), url.scheme?.lowercased() == "https",
              url.user == nil, url.password == nil, url.port == nil || url.port == 443,
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    static func calendar(_ text: String) -> URL? {
        guard let url = secure(text), let host = url.host?.lowercased(),
              ["calendar.google.com", "www.google.com", "google.com"].contains(host),
              url.path.hasPrefix("/calendar/event") || url.path.hasPrefix("/calendar/u/") ||
              url.path.hasPrefix("/calendar/r/eventedit/") else { return nil }
        return url
    }

    static func conference(_ text: String) -> URL? {
        guard let url = secure(text), let host = url.host?.lowercased() else { return nil }
        let path = url.path.lowercased()
        switch host {
        case "meet.google.com":
            guard path.wholeMatch(of: #/\/(?:[a-z]{3}-[a-z]{4}-[a-z]{3}|lookup/[\w-]+)/?/#) != nil else { return nil }
        case "teams.microsoft.com", "teams.live.com", "teams.cloud.microsoft":
            guard path.hasPrefix("/l/meetup-join/") || path.hasPrefix("/meet/") else { return nil }
        case _ where ["zoom.us", "zoom.com", "zoomgov.com"].contains(where: { host == $0 || host.hasSuffix("." + $0) }):
            guard ["/j/", "/my/", "/s/", "/w/", "/wc/"].contains(where: path.hasPrefix) else { return nil }
        case _ where host == "webex.com" || host.hasSuffix(".webex.com"):
            guard path.contains("/meet/") || path.contains("/j.php") || path.contains("/join/") else { return nil }
        default: return nil
        }
        return url
    }

    // Only Google's own meeting and event pages receive an account hint.
    static func accountURL(_ url: URL, account: String) -> URL? {
        let calendarPage = calendar(url.absoluteString) != nil
        guard calendarPage || conference(url.absoluteString) != nil else { return nil }
        guard calendarPage || url.host?.lowercased() == "meet.google.com" else { return url }
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        var query = (parts.queryItems ?? []).filter { $0.name.lowercased() != "authuser" }
        query.append(URLQueryItem(name: "authuser", value: account))
        parts.queryItems = query
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return parts.url
    }
}

struct MeetingPanelRequest: Identifiable {
    let id = UUID()
    let meeting: Meeting
    let proposal: RSVP?
    let destination: URL?
}

extension GCalEvent {
    var replyAddress: String? {
        guard organizer?.isSelf != true, recurrence == nil, status != "cancelled",
              let own = attendees?.filter({ $0.isSelf == true }), own.count == 1,
              let person = own.first, person.organizer != true, let email = person.email, !email.isEmpty
        else { return nil }
        return email
    }

    var conferenceURL: URL? {
        if let hangoutLink, let url = MeetingLink.conference(hangoutLink) { return url }
        for entry in conferenceData?.entryPoints ?? [] where entry.entryPointType == "video" {
            if let value = entry.uri, let url = MeetingLink.conference(value) { return url }
        }
        // Some providers include only a link in the location or HTML invitation.
        for value in [location, description].compactMap({ $0 }) {
            let text = value.replacingOccurrences(of: "&amp;", with: "&")
            for match in text.matches(of: #/https://[^\s<>"']+/#) {
                let candidate = String(match.0).trimmingCharacters(in: CharacterSet(charactersIn: ".,;)"))
                if let url = MeetingLink.conference(candidate) { return url }
            }
        }
        return nil
    }
}

struct ChromeProfile: Hashable, Identifiable, Sendable {
    let id: String
    let name: String
    let account: String
    var label: String { account.isEmpty || account == name ? name : "\(name) · \(account)" }

    static func installed() -> [Self] {
        let root = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Google/Chrome", isDirectory: true)
        guard let data = try? Data(contentsOf: root.appendingPathComponent("Local State")) else { return [] }
        return profiles(in: data).filter {
            FileManager.default.fileExists(atPath: root.appendingPathComponent($0.id).path)
        }
    }

    static func profiles(in data: Data) -> [Self] {
        guard let state = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let profile = state["profile"] as? [String: Any],
              let entries = profile["info_cache"] as? [String: [String: Any]] else { return [] }
        return entries.compactMap { id, entry in
            guard id == "Default" || id.wholeMatch(of: /Profile [0-9]+/) != nil,
                  entry["is_omitted_from_profile_list"] as? Bool != true else { return nil }
            return Self(id: id, name: entry["name"] as? String ?? id,
                        account: entry["user_name"] as? String ?? "")
        }.sorted { $0.label < $1.label }
    }

    static func match(_ account: String, among profiles: [Self], selection: String?) -> Self? {
        if let selection, !selection.isEmpty { return profiles.first { $0.id == selection } }
        let matches = profiles.filter { !$0.account.isEmpty && $0.account.caseInsensitiveCompare(account) == .orderedSame }
        return matches.count == 1 ? matches.first : nil
    }
}
