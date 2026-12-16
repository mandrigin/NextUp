import SwiftUI

// Render just the actual countdown view. No Calendar, Keychain or camera access.
// Use a fixed, anonymous fixture so no real meeting details enter the image.
@main
struct Screenshot {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let defaults = UserDefaults(suiteName: "NextUp.screenshot." + UUID().uuidString)!
        let model = AppModel(defaults: defaults)
        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 14, hour: 9, minute: 12))!
        let start = now.addingTimeInterval(18 * 60)
        let event = Meeting(id: "demo", title: "Private meeting", start: start,
                            end: start.addingTimeInterval(45 * 60), calendarName: "Work",
                            calendarColor: "#86C9F9", account: "example@example.com")
        let view = Spotlight(meeting: event, now: now, size: CGSize(width: 1080, height: 520), idle: false)
            .padding(32)
            .background(Instrument.caseColor)
            .environment(model)
            .environment(\.colorScheme, .dark)
            .environment(\.locale, Locale(identifier: "en_GB"))
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.cgImage,
              let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: URL(fileURLWithPath: "docs/countdown.png"), options: .atomic)
    }
}
