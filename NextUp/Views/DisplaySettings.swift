import SwiftUI

struct DisplaySettings: View {
    private enum Pane { case guardMode, hidden }
    @Environment(\.dismiss) private var dismiss
    @State private var pane = Pane.guardMode

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 24) {
                Picker("Display Settings", selection: $pane) {
                    Text("Guard Mode").tag(Pane.guardMode)
                    Text("Hidden meetings").tag(Pane.hidden)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Button("Done") { dismiss() }
                    .keyboardShortcut(pane == .guardMode ? .defaultAction : nil)
            }
            switch pane {
            case .guardMode:
                ScrollView {
                    GuardSettings()
                        .padding(.trailing, 14)
                        .padding(.vertical, 3)
                }
                .scrollBounceBehavior(.basedOnSize)
            case .hidden:
                HiddenMeetingSettings()
            }
        }
        .frame(width: 460, height: 550)
        .padding(24)
        .onExitCommand { dismiss() }
    }
}

private struct HiddenMeetingSettings: View {
    @Environment(AppModel.self) private var model
    @State private var title = ""
    @FocusState private var editing: Bool

    private var duplicate: Bool { model.hiddenMeetings.contains(title) }
    private var canHide: Bool { title.contains { !$0.isWhitespace } && !duplicate }

    var body: some View {
        let titles = model.hiddenMeetings.titles
        VStack(alignment: .leading, spacing: 12) {
            Text("Hide by title").font(.title2.bold())
            Text("Hide every meeting with this exact title across all calendars on this Mac. Capitalization and extra spaces don’t matter.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                TextField("Meeting title", text: $title)
                    .textFieldStyle(.roundedBorder)
                    .focused($editing)
                    .onSubmit(hide)
                Button("Hide", action: hide)
                    .disabled(!canHide)
            }
            .controlSize(.large)
            if duplicate {
                Text("This title is already hidden.").foregroundStyle(.secondary)
            }
            List(titles, id: \.self) { title in
                HStack {
                    Text(title).lineLimit(2).help(title)
                    Spacer()
                    Button("Show") { model.hiddenMeetings.show(title) }
                        .buttonStyle(.bordered)
                        .accessibilityLabel("Show meetings titled \(title)")
                }
                .padding(.vertical, 3)
            }
            .listStyle(.inset)
            .overlay {
                if titles.isEmpty {
                    ContentUnavailableView("No hidden meetings", systemImage: "eye",
                        description: Text("Enter a title above or right-click a meeting in the agenda."))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            Text("Hidden meetings stay in Google Calendar. NextUp ignores them for countdowns, reminders and free time until you choose Show.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { editing = true }
    }

    private func hide() {
        guard canHide else { return }
        model.hiddenMeetings.hide(title)
        title = ""
        editing = true
    }
}

private struct GuardSettings: View {
    @Environment(AppModel.self) private var model
    @AppStorage("crtEffects") private var effects = false
    @State private var preview = 0.5
    @State private var supportsVibration = false

    var body: some View {
        @Bindable var dim = model.dim
        @Bindable var confirmation = dim.confirmation
        VStack(alignment: .leading, spacing: 12) {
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
            Toggle("Ask before starting Guard Mode", isOn: $confirmation.askBeforeStarting)
            Text("Press Esc and authenticate to leave Guard Mode. Your Mac stays unlocked. Use ⌃⌘Q for the macOS Lock Screen.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { supportsVibration = DeskSensor.supported }
    }
}
