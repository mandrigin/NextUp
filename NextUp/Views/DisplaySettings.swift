import SwiftUI

struct DisplaySettings: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("crtEffects") private var effects = false
    @State private var preview = 0.5
    @State private var supportsVibration = false

    var body: some View {
        @Bindable var dim = model.dim
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Dim Mode").font(.title.bold())
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            let seconds = (1 - preview) * Double(dim.leadMinutes * 60)
            VStack(spacing: 8) {
                VStack(spacing: 2) {
                    DurationDisplay(reading: CounterReading(interval: seconds), color: dim.light.digitColor ?? (seconds == 0 ? Instrument.mint : Instrument.amber), effects: effects)
                        .frame(height: 55)
                        .overlay { if effects { Scanlines() } }
                    Text("Design review").font(.title2.bold())
                }
                .opacity(Glance.intensity(secondsToStart: seconds, leadMinutes: dim.leadMinutes, faint: dim.faint))
                .frame(maxWidth: .infinity).frame(height: 114)
                .background(.black, in: RoundedRectangle(cornerRadius: 14))
                HStack {
                    Text("\(dim.leadMinutes) min before")
                    Slider(value: $preview, in: 0...1) { Text("Preview brightness") }.labelsHidden()
                    Text("Start")
                }.font(.callout).foregroundStyle(.secondary)
            }
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 10) {
                GridRow {
                    Text("Dim after")
                    Picker("Dim after", selection: $dim.idleSeconds) {
                        ForEach([5, 15, 30, 60, 120], id: \.self) { Text("\($0) seconds").tag($0) }
                    }.labelsHidden()
                }
                GridRow {
                    Text("Start brightening")
                    Picker("Lead time", selection: $dim.leadMinutes) {
                        ForEach([5, 10, 15, 30, 60], id: \.self) { Text("\($0) minutes before").tag($0) }
                    }.labelsHidden()
                }
            }
            Toggle("CRT glow and scanlines", isOn: $effects)
            Toggle("Show a faint agenda instead of black between calls", isOn: $dim.faint)
            Divider()
            if supportsVibration || dim.vibrationEnabled {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Toggle("Wake on vibration", isOn: $dim.vibrationEnabled)
                        Spacer()
                        if dim.vibrationEnabled {
                            Text(dim.light.level == nil ? "55% fallback" : "\(Int((dim.light.brightness * 100).rounded()))% in this light")
                                .monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                    if dim.vibrationEnabled, let level = dim.light.level {
                        HStack(spacing: 10) {
                            Text("Dark 30%")
                            GeometryReader { area in
                                Capsule().fill(LinearGradient(colors: [Color(.sRGB, red: 1, green: 0, blue: 0),
                                                                       Color(.sRGB, red: 1, green: 0.675, blue: 0), .white],
                                                               startPoint: .leading, endPoint: .trailing))
                                    .overlay(alignment: .leading) {
                                        Circle().fill(.black).stroke(.white, lineWidth: 2)
                                            .frame(width: 10, height: 10)
                                            .offset(x: (area.size.width - 10) * level)
                                    }
                            }.frame(height: 5)
                            Text("Bright 80%")
                        }
                        .font(.caption).foregroundStyle(.secondary)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("Red at 30% in the dark, white at 80% in bright light")
                    }
                    if dim.vibrationUnavailable || !supportsVibration {
                        Text("Accelerometer unavailable. Move the mouse or type to wake.").foregroundStyle(.orange)
                    } else {
                        Text("Footsteps or a desk tap brighten the countdown for \(dim.idleSeconds) seconds. If it’s already brighter, it stays that way.")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Toggle("Wake on camera motion", isOn: Binding(get: { dim.cameraEnabled }, set: { value in
                Task { await dim.enableCamera(value) }
            })).disabled(dim.requesting)
            if dim.cameraEnabled {
                Picker("Sensitivity", selection: $dim.threshold) {
                    Text("Low").tag(32)
                    Text("Medium").tag(22)
                    Text("High").tag(12)
                }.pickerStyle(.segmented)
            }
            Text(dim.cameraStatus ?? "Camera wake uses on-device motion detection. No video is saved.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Divider()
            Label("Lock your Mac with Control–Command–Q", systemImage: "lock.fill").font(.headline)
            Text("Dim Mode leaves your Mac unlocked. Locking hides the agenda and mutes supported outputs until unlock. NextUp prevents idle sleep only on AC, even with the window closed.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: 440).padding(24)
        .onAppear { supportsVibration = DeskSensor.supported }
        .onExitCommand { dismiss() }
    }
}
