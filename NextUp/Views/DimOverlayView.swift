import SwiftUI

struct DimOverlayView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if model.dim.awake {
                AgendaView(overlay: true)
            } else {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let now = context.date
                    let dim = model.dim
                    let time = ProcessInfo.processInfo.systemUptime
                    let glance = Glance(meetings: model.meetings, now: now)
                    let event = glance.featured
                    let scheduled = event.map {
                        Glance.intensity(secondsToStart: $0.start.timeIntervalSince(now), leadMinutes: dim.leadMinutes, faint: dim.faint, unconfirmed: $0.unconfirmed)
                    } ?? 0
                    let intensity = dim.vibration.intensity(at: time, scheduled: scheduled, light: dim.light)
                    VStack(spacing: 20) {
                        GeometryReader { geometry in
                            if intensity > 0 {
                                Spotlight(meeting: event, now: now, size: geometry.size, idle: true)
                            }
                        }
                        .opacity(intensity)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: intensity)

                        if let invitation = glance.pendingReminder(at: now, leadMinutes: dim.leadMinutes) {
                            let level = Glance.intensity(secondsToStart: invitation.start.timeIntervalSince(now),
                                                         leadMinutes: dim.leadMinutes, faint: dim.faint, unconfirmed: true)
                            HStack(spacing: 18) {
                                Text(invitation.response?.label ?? "").fontWeight(.medium)
                                Text(invitation.title).fontWeight(.bold).layoutPriority(-1)
                                Spacer(minLength: 0)
                                Text(RelativeTime.clock(invitation.start, relativeTo: now)).monospacedDigit()
                            }
                            .font(.system(size: 32)).lineLimit(1).minimumScaleFactor(0.6)
                            .foregroundStyle(Instrument.ivory)
                            .padding(.horizontal, 24).padding(.vertical, 14)
                            .overlay { RoundedRectangle(cornerRadius: 16).stroke(Instrument.ivory, lineWidth: 2) }
                            .opacity(level)
                        }
                    }
                    .padding(48)
                }
            }
        }
        .overlay(alignment: .bottom) {
            if let progress = model.dim.dimProgress {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Color(hex: "4A4034"))
                        Rectangle().fill(Instrument.amber)
                            .frame(width: geometry.size.width * progress)
                            .animation(reduceMotion ? nil : .linear(duration: 0.25), value: progress)
                    }
                }
                .frame(height: 10)
                .opacity(model.dim.awake ? 1 : model.dim.light.brightness)
                .accessibilityLabel("Dimming in \(Int(ceil(progress * Double(model.dim.idleSeconds)))) seconds")
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: model.dim.awake ? 0.12 : 0.6), value: model.dim.awake)
    }
}
