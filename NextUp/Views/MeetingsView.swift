import SwiftUI

struct MeetingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("alwaysOnTop") private var alwaysOnTop = false

    var body: some View {
        AgendaView(overlay: false)
            .task {
                while !Task.isCancelled {
                    if !model.dim.active { model.dim.updateLight() }
                    do { try await Task.sleep(for: .seconds(2)) } catch { break }
                }
            }
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button { Task { await model.retry() } } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    .disabled(model.isRefreshing)
                    .keyboardShortcut("r")
                    .help("Refresh calendars (⌘R)")
                    Toggle(isOn: $alwaysOnTop) { Label("On top", systemImage: "pin") }
                        .toggleStyle(.button)
                        .help("Keep this window on top")
                    Button { model.showCalendars.toggle() } label: {
                        Label("Calendars", systemImage: "calendar")
                    }
                    .keyboardShortcut("k")
                    .help("Choose calendars and accounts (⌘K)")
                    .popover(isPresented: Bindable(model).showCalendars, arrowEdge: .bottom) { CalendarPickerView() }
                    Button { model.showSettings = true } label: {
                        Label("Display settings", systemImage: "slider.horizontal.3")
                    }
                    .help("Display settings (⌘,)")
                    Button { model.dim.enter(model) } label: {
                        Label("Dim Mode", systemImage: "moon.fill").labelStyle(.titleAndIcon)
                    }
                    .help("Full-screen agenda (⌘D) · Mac stays unlocked")
                    Button { model.showGuard = true } label: {
                        Label("Guard…", systemImage: "lock.shield").labelStyle(.titleAndIcon)
                    }
                    .disabled(model.isSigningIn)
                    .help("Guarded Dim Mode (⇧⌘D) · Authenticate to leave")
                }
            }
    }
}

private let gold = Instrument.amber
private let mint = Instrument.mint

struct AgendaView: View {
    @Environment(AppModel.self) private var model
    var overlay: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let now = context.date
            let glance = Glance(meetings: model.meetings, now: now)
            let empty = glance.featured == nil
            let others = glance.visible.filter { $0.id != glance.featured?.id }
            GeometryReader { geometry in
                let size = geometry.size
                let margin = min(48, size.width * 0.025)
                let rowHeight = min(86, max(47, size.height * 0.086))
                let rows = min(3, others.count, max(1, Int(size.height / 223)))
                let listHeight = CGFloat(rows) * rowHeight
                VStack(spacing: 0) {
                    header(now: now, width: size.width, showClock: !empty)
                        .padding(.horizontal, 8)
                        .padding(.top, overlay ? 22 : 4)
                        .padding(.bottom, 13)
                    GeometryReader { area in
                        Spotlight(meeting: glance.featured, now: now, size: area.size, idle: false)
                            .modifier(LiveSwipe(meeting: glance.featured, now: now))
                    }
                    if !others.isEmpty {
                        ScrollView {
                            VStack(spacing: 0) {
                                ForEach(others) { meeting in
                                    agendaRow(meeting, now: now, height: rowHeight)
                                        .modifier(LiveSwipe(meeting: meeting, now: now))
                                }
                            }
                        }
                        .frame(height: listHeight)
                        .scrollBounceBehavior(.basedOnSize)
                        .padding(.horizontal, 12)
                        .padding(.top, 6)
                    }
                    if !empty || model.statusLine != nil || model.isSigningIn || model.dim.guarded || model.dim.cameraStatus != nil || (overlay && model.dim.vibrationEnabled) {
                        footer(now: now)
                            .padding(.horizontal, 8)
                            .padding(.vertical, overlay ? 26 : 15)
                    }
                }
                .padding(.horizontal, margin)
                .background((empty ? Color.black : Instrument.caseColor).ignoresSafeArea())
            }
        }
    }

    private func header(now: Date, width: CGFloat, showClock: Bool) -> some View {
        HStack(spacing: 16) {
            if showClock {
                Text(now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    .font(.system(size: min(24, width * 0.021), weight: .medium))
                    .foregroundStyle(Instrument.muted)
            }
            Spacer(minLength: 4)
            if model.canUndoDismissal(at: now) {
                Button { model.undoDismissal() } label: {
                    Label("Undo dismiss", systemImage: "arrow.uturn.backward")
                }.help("Restore the last dismissed live meeting")
            }
            if let message = model.dim.unlockMessage, overlay {
                Text(message).foregroundStyle(gold)
            }
            if showClock {
                Text(now.formatted(.dateTime.hour().minute()))
                    .font(.system(size: min(44, width * 0.031), weight: .bold, design: .monospaced))
                    .foregroundStyle(Instrument.ivory)
            }
            if overlay {
                Button(model.dim.guarded ? "Unlock  esc" : "Exit  esc") { model.dim.leave() }
                    .controlSize(.large).disabled(model.dim.authenticating)
            }
        }.lineLimit(1)
    }

    private func agendaRow(_ item: Meeting, now: Date, height: CGFloat) -> some View {
        let live = item.start <= now
        let fontSize = min(30, height * 0.35)
        return HStack(spacing: 18) {
            Text(RelativeTime.clock(item.start, relativeTo: now))
                .foregroundStyle(Instrument.muted)
                .monospacedDigit()
            Rectangle().fill(Color(hex: item.calendarColor)).frame(width: 5, height: height * 0.45)
            if let label = item.response?.label {
                Text(label).font(.system(size: max(12, height * 0.22), weight: .semibold))
                    .foregroundStyle(Instrument.ivory)
                    .layoutPriority(1)
            }
            Text(item.title).help(item.title + " · " + item.calendarName)
            Spacer(minLength: 0)
            Text(live ? "Live · " + RelativeTime.countdown(to: item.end, now: now) + " left" : "in " + RelativeTime.countdown(to: item.start, now: now))
                .foregroundStyle(live ? mint : Instrument.muted)
                .monospacedDigit()
                .layoutPriority(1)
        }
        .lineLimit(1)
        .foregroundStyle(Instrument.ivory)
        .font(.system(size: fontSize, weight: .semibold))
        .frame(height: height)
        .overlay(alignment: .top) { Divider() }
    }

    private func footer(now: Date) -> some View {
        HStack(spacing: 10) {
            if overlay && model.dim.vibrationEnabled {
                Label(model.dim.vibrationUnavailable ? "Vibration unavailable" : "Wake on vibration", systemImage: "waveform")
                    .foregroundStyle(Instrument.muted)
            }
            if overlay && model.dim.guarded {
                Label("Guarded", systemImage: "lock.shield.fill").foregroundStyle(mint)
                if let status = model.dim.cameraStatus { Text(status) }
                if model.stale { Text("Using saved schedule").foregroundStyle(gold) }
                if let notice = model.notice { Text(notice).foregroundStyle(gold) }
            } else if model.isSigningIn {
                Text("Waiting for Google…")
                Button("Cancel") { model.cancelSignIn() }
            } else if let status = model.statusLine {
                Label(model.notice ?? (model.needsSignIn ? (status.hasPrefix("Keychain") ? "Keychain access needed" : "Reconnect Google") : "Sync paused · Retrying"), systemImage: "exclamationmark.triangle")
                    .foregroundStyle(gold).help(status)
                if let date = model.lastUpdated { Text("Saved " + RelativeTime.clock(date, relativeTo: now)) }
                if !overlay {
                    if model.notice != nil { Button("Dismiss") { model.notice = nil } }
                    else if model.needsSignIn {
                        Button("Retry") { Task { await model.retry() } }.disabled(model.isRefreshing)
                        Button("Sign in") { model.signIn() }
                    }
                    else { Button("Retry") { Task { await model.retry() } }.disabled(model.isRefreshing) }
                }
            } else if overlay {
                Text(model.dim.cameraStatus ?? "Move or type to wake")

            } else {
                Button { model.showCalendars = true } label: {
                    Label("\(model.selectedCalendars.count) selected", systemImage: "calendar")
                }.buttonStyle(.plain)
                if let date = model.lastUpdated { Text("·  Updated " + RelativeTime.clock(date, relativeTo: now)) }
                if model.isRefreshing && model.lastUpdated == nil { ProgressView().controlSize(.small) }
            }
            Spacer()
            Label(model.power.status, systemImage: model.power.systemHeld ? "cup.and.saucer.fill" : "battery.50")
                .help("NextUp keeps this Mac awake on AC even when locked. The display can sleep outside Dim Mode.")
            Text("·  Lock Mac  ⌃⌘Q")
        }
        .foregroundStyle(Instrument.muted)
        .font(.system(size: 13, weight: .medium, design: .monospaced))
        .lineLimit(1)
    }
}

struct Spotlight: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorSchemeContrast) private var contrast
    @AppStorage("crtEffects") private var effects = false
    let meeting: Meeting?
    let now: Date
    let size: CGSize
    let idle: Bool

    private var phosphor: Bool { effects && contrast != .increased }

    var body: some View {
        let width = max(0, size.width)
        let height = max(0, size.height)
        let scale = max(0.1, min(width / 980, height / 490))
        VStack(spacing: 0) {
            if let meeting {
                let live = meeting.isLive(at: now)
                let accent = model.dim.light.digitColor ?? (live ? mint : gold)
                let reading = CounterReading(interval: (live ? meeting.end : meeting.start).timeIntervalSince(now))
                HStack(spacing: 14 * scale) {
                    if let label = meeting.response?.label {
                        Text(label)
                            .foregroundStyle(Instrument.ivory)
                            .padding(.horizontal, 12 * scale)
                            .padding(.vertical, 3 * scale)
                            .overlay { Capsule().stroke(Instrument.ivory, lineWidth: max(1, 1.5 * scale)) }
                    }
                    Text(live ? "Live · ends in" : "Starts in")
                        .foregroundStyle(Instrument.muted)
                }
                    .font(.system(size: max(14, 26 * scale), weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .accessibilityHidden(true)
                    .padding(.bottom, 20 * scale)

                DurationDisplay(reading: reading, color: accent, effects: phosphor, outlined: meeting.unconfirmed)
                    .frame(width: width * 0.92, height: height * 0.505)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel((meeting.response?.label.map { $0 + ", " } ?? "") + (live ? "Live, ends in " : "Starts in ") + reading.spoken)
                    .padding(.bottom, 18 * scale)

                Text(meeting.title)
                    .font(.system(size: 76 * scale, weight: .bold))
                    .tracking(-1.4 * scale)
                    .foregroundStyle(Instrument.ivory)
                    .lineLimit(2).minimumScaleFactor(0.47)
                    .frame(maxHeight: 101 * scale)
                    .padding(.horizontal, width * 0.03)
                    .help(meeting.title)

                HStack(spacing: 14 * scale) {
                    Text(RelativeTime.range(of: meeting, now: now))
                        .foregroundStyle(Instrument.ivory)
                        .layoutPriority(1)
                    RoundedRectangle(cornerRadius: 2).fill(Color(hex: meeting.calendarColor))
                        .frame(width: 14 * scale, height: 14 * scale)
                    Text(meeting.calendarName)
                }
                .lineLimit(1).minimumScaleFactor(0.7)
                .font(.system(size: 26 * scale, weight: .medium, design: .monospaced))
                .foregroundStyle(Instrument.muted)
                .padding(.horizontal, width * 0.04)
                .padding(.top, 5 * scale)
                if idle && model.stale { Text("Saved schedule").foregroundStyle(gold) }
            } else {
                empty(scale: scale)
            }
        }
        .multilineTextAlignment(.center)
        .frame(width: width, height: height)
        .overlay { if phosphor && meeting != nil { Scanlines() } }
    }

    @ViewBuilder
    private func empty(scale: CGFloat) -> some View {
        let loading = model.verifying && model.lastUpdated == nil
        let none = model.selectedCalendars.isEmpty && !model.stale
        let clear = !loading && !none && !model.stale
        let title = loading ? "Checking calendars…" : none ? "No calendars selected" :
            model.stale ? "Schedule unconfirmed" : "No meetings in the next 4 hours"
        Text(title)
            .font(.system(size: clear ? min(28, max(17, 21 * scale)) : 55 * scale, weight: clear ? .medium : .bold))
            .foregroundStyle(clear ? Color.secondary : Instrument.ivory)
            .lineLimit(2).minimumScaleFactor(0.65)
            .padding(.horizontal, 20)
        if none && !model.dim.active {
            Button("Choose calendars…") { model.showCalendars = true }.controlSize(.large)
        } else if !loading && model.stale {
            Text("Waiting for Google Calendar").foregroundStyle(gold)
        }
    }
}
