import SwiftUI

// Render the actual countdown and Dock artwork. No Calendar, Keychain or camera access.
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
        try render(view, to: "docs/countdown.png")

        let diagram = DimTimeline(meeting: event)
            .environment(model)
            .environment(\.colorScheme, .dark)
            .environment(\.locale, Locale(identifier: "en_GB"))
        try render(diagram, to: "docs/dim-mode.png")

        let state = DockState(meetings: [event], now: start.addingTimeInterval(-231 * 60), stale: false)
        let supplies: [PowerSupply] = [.battery, .external, .charging]
        let images = try supplies.map {
            guard let image = DockFace(state: state, supply: $0).image() else { throw CocoaError(.fileWriteUnknown) }
            return image
        }
        let dock = HStack(spacing: 32) {
            ForEach(images.indices, id: \.self) { index in
                VStack(spacing: 10) {
                    Image(decorative: images[index], scale: 2)
                        .resizable().interpolation(.high).frame(width: 120, height: 120)
                        .shadow(color: .black.opacity(0.18), radius: 3, y: 3)
                    Text(["On battery", "Plugged in", "Charging"][index])
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color(hex: "24364A"))
                }
            }
        }
        .padding(.horizontal, 36)
        .padding(.vertical, 26)
        .background(LinearGradient(colors: [Color(hex: "EFF4FA"), Color(hex: "CEDEEE")],
                                   startPoint: .top, endPoint: .bottom))
        try render(dock, to: "docs/dock.png")
    }

    @MainActor static func render(_ view: some View, to path: String) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.cgImage,
              let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: URL(fileURLWithPath: path), options: .atomic)
    }
}

// Use the same opacity curve as DimOverlayView. Omit the offline badge for the fictional event.
private struct DimTimeline: View {
    let meeting: Meeting
    private let minutes = [60, 40, 20, 0]

    private func intensity(_ remaining: Int) -> Double {
        Glance.intensity(secondsToStart: Double(remaining * 60), leadMinutes: 60, faint: false)
    }

    var body: some View {
        VStack(spacing: 22) {
            HStack(spacing: 0) {
                ForEach(minutes, id: \.self) { remaining in
                    VStack(spacing: 16) {
                        Text(remaining == 0 ? "Meeting starts" : "\(remaining) min before")
                            .font(.system(size: 25, weight: .semibold))
                            .foregroundStyle(remaining == 0 ? Instrument.mint : Instrument.ivory)
                        Spotlight(meeting: meeting, now: meeting.start.addingTimeInterval(Double(-remaining * 60)),
                                  size: CGSize(width: 258, height: 138), idle: false)
                            .opacity(intensity(remaining))
                            .frame(width: 282, height: 164)
                            .background(.black, in: RoundedRectangle(cornerRadius: 12))
                            .overlay { RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(0.23), lineWidth: 1.5) }
                    }
                    .frame(width: 300)
                }
            }
            Canvas { context, size in
                let points = minutes.enumerated().map { index, remaining in
                    CGPoint(x: 150 + 300 * CGFloat(index), y: 86 - 74 * intensity(remaining))
                }
                let base = CGPoint(x: 9, y: 86)
                var line = Path()
                line.addLines([base] + points)
                let amber = Instrument.amber
                var fill = line
                fill.addLine(to: CGPoint(x: 1050, y: 86))
                fill.closeSubpath()
                context.fill(fill, with: .linearGradient(Gradient(colors: [amber.opacity(0.3), .clear]),
                                                         startPoint: points[3], endPoint: CGPoint(x: 1050, y: 86)))
                context.stroke(line, with: .linearGradient(Gradient(colors: [.gray, amber, amber]),
                                                           startPoint: points[0], endPoint: points[3]), lineWidth: 4)
                for (index, point) in points.enumerated() {
                    var guide = Path()
                    guide.move(to: point)
                    guide.addLine(to: CGPoint(x: point.x, y: 99))
                    context.stroke(guide, with: .color(.white.opacity(0.4)), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                    let color = index == 3 ? Instrument.mint : (index == 0 ? Instrument.muted : amber)
                    context.fill(Path(ellipseIn: CGRect(x: point.x - 8, y: point.y - 8, width: 16, height: 16)), with: .color(color))
                }
            }
            .frame(width: 1200, height: 100)
            HStack(spacing: 0) {
                ForEach(minutes, id: \.self) { remaining in
                    Text("\(Int((intensity(remaining) * 100).rounded()))%")
                        .font(.system(size: 32, weight: .bold, design: .monospaced))
                        .foregroundStyle(remaining == 0 ? Instrument.mint : (remaining == 60 ? Instrument.muted : Instrument.amber))
                        .frame(width: 300)
                }
            }
            .padding(.top, -16)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 32)
        .background(Color(hex: "131615"))
    }
}
