import SwiftUI

struct DimOverlayView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if model.dim.awake {
                AgendaView(overlay: true)
                    .overlay(alignment: .bottom) {
                        if let progress = model.dim.dimProgress {
                            GeometryReader { geometry in
                                ZStack(alignment: .leading) {
                                    Rectangle().fill(Color(hex: "4A4034"))
                                    Rectangle().fill(Color(hex: "FFAA49"))
                                        .frame(width: geometry.size.width * progress)
                                        .animation(reduceMotion ? nil : .linear(duration: 0.25), value: progress)
                                }
                            }
                            .frame(height: 10)
                            .accessibilityLabel("Dimming in \(Int(ceil(progress * Double(model.dim.idleSeconds)))) seconds")
                            .allowsHitTesting(false)
                        }
                    }
            } else {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let now = context.date
                    let glance = Glance(meetings: model.meetings, now: now)
                    let event = glance.featured
                    let intensity = event.map {
                        Glance.intensity(secondsToStart: $0.start.timeIntervalSince(now), leadMinutes: model.dim.leadMinutes, faint: model.dim.faint)
                    } ?? (model.dim.faint ? 0.13 : 0)
                    if let event, intensity > 0 {
                        GeometryReader { geometry in
                            Spotlight(meeting: event, now: now, size: geometry.size, idle: true)
                                .opacity(intensity)
                        }
                        .padding(48)
                    }
                }
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: model.dim.awake ? 0.12 : 0.6), value: model.dim.awake)
    }
}
