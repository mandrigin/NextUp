import Foundation

enum CalendarReference {
    static func calendarID(from input: String) -> String? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if looksLikeID(text) { return text }
        if text.contains("://") { return calendarID(fromLink: text) }
        return nil
    }

    private static func looksLikeID(_ text: String) -> Bool {
        !text.isEmpty && !text.contains(where: { $0.isWhitespace }) && !text.contains("://") && !text.contains("/")
            && (text.contains("@") || text.hasPrefix("#"))
    }

    private static func calendarID(fromLink text: String) -> String? {
        guard let components = URLComponents(string: text), let host = components.host?.lowercased() else { return nil }
        guard host == "google.com" || host.hasSuffix(".google.com") else { return nil }
        if let cid = components.queryItems?.first(where: { $0.name == "cid" })?.value {
            return decodedCID(cid) ?? (looksLikeID(cid) ? cid : nil)
        }
        let parts = components.path.split(separator: "/").map(String.init)
        if let index = parts.firstIndex(of: "ical"), index + 1 < parts.count, looksLikeID(parts[index + 1]) {
            return parts[index + 1]
        }
        return nil
    }

    private static func decodedCID(_ cid: String) -> String? {
        var base64 = cid.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while base64.count % 4 != 0 { base64.append("=") }
        guard let data = Data(base64Encoded: base64), let decoded = String(data: data, encoding: .utf8) else { return nil }
        return looksLikeID(decoded) ? decoded : nil
    }
}
