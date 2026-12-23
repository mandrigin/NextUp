import SwiftUI

struct SchedulerView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(SchedulerProvider.preference) private var provider = SchedulerProvider.codex
    @AppStorage("schedulerUseAI") private var useAI = true
    @Bindable var chat: SchedulerChat
    @FocusState private var typing: Bool
    @State private var copied: Date?

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            transcript
            composer
        }
        .frame(maxWidth: 620, maxHeight: .infinity)
        .frame(maxWidth: .infinity)
        .background(Color(hex: "131616").ignoresSafeArea())
        .onAppear { typing = true }
        .onExitCommand { model.showScheduler = false }
        .onChange(of: useAI) { chat.stop() }
        .onChange(of: provider) { chat.stop() }
        .onDisappear { chat.stop() }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "bubble.left.and.bubble.right.fill")
                .font(.system(size: 17)).foregroundStyle(Instrument.mint)
            Text("Scheduler").font(.headline)
            if let zone = TimeZone.current.abbreviation() {
                Text(zone).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                chat.clear()
                copied = nil
                typing = true
            } label: { Image(systemName: "square.and.pencil").frame(width: 26, height: 26) }
            .help("New chat").accessibilityLabel("New chat")
            Button { model.showScheduler = false } label: {
                Image(systemName: "xmark").frame(width: 26, height: 26)
            }
            .help("Close chat (Esc)").accessibilityLabel("Close chat")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private var transcript: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if chat.turns.isEmpty {
                        introduction
                    } else {
                        ForEach(chat.turns) { turn in
                            exchange(turn, pending: chat.searching && turn.id == chat.turns.last?.id)
                        }
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(.horizontal, 18).padding(.top, 22)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onAppear { if !chat.turns.isEmpty { reader.scrollTo("end", anchor: .bottom) } }
            .onChange(of: chat.turns.last?.id) { reader.scrollTo("end", anchor: .bottom) }
            .onChange(of: chat.searching) {
                withAnimation(.easeOut(duration: 0.15)) { reader.scrollTo("end", anchor: .bottom) }
            }
        }
    }

    private var introduction: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("When would you like to meet?")
                .font(.system(size: 22, weight: .semibold)).foregroundStyle(Instrument.ivory)
            Text(useAI ? "Ask \(provider.name) about the week ahead. I’ll check suggested times against your local agenda." : "Tell me the day and how long you need. I’ll use your seven-day agenda on this Mac.")
                .foregroundStyle(Instrument.muted)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 8) {
                example("Find 20 minutes tomorrow")
                if useAI {
                    example("Which morning is best for an hour of focus?")
                    example("Join my next meeting")
                } else {
                    example("30 minutes on Friday afternoon")
                }
            }
            .padding(.top, 6)
        }
    }

    private func example(_ message: String) -> some View {
        Button { send(message) } label: {
            HStack(spacing: 8) {
                Text(message)
                Image(systemName: "arrow.up.right").font(.caption)
            }
            .foregroundStyle(Instrument.mint)
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(Instrument.mint.opacity(0.075), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func exchange(_ turn: SchedulerChat.Turn, pending: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Spacer(minLength: 32)
                Text(verbatim: turn.question)
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 13).padding(.vertical, 10)
                    .background(Color(hex: "23483E"), in: RoundedRectangle(cornerRadius: 16))
            }
            HStack(spacing: 8) {
                if pending { ProgressView().controlSize(.small) }
                Text(verbatim: turn.answer).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let target = turn.target { MeetingActionCard(target: target) }
            if !turn.slots.isEmpty {
                VStack(spacing: 0) {
                    ForEach(turn.slots) { slot in
                        let best = slot.id == turn.slots.first?.id
                        if !best { Divider() }
                        suggestion(slot, best: best)
                    }
                }
                .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
            }
            if let prompt = turn.prompt {
                HStack {
                    Text(turn.source)
                    Text("·")
                    InputPreview(prompt: prompt)
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            if let updated = turn.updated {
                Label("Local agenda · Updated \(RelativeTime.clock(updated, relativeTo: .now))", systemImage: "calendar")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func suggestion(_ slot: CallSlot, best: Bool) -> some View {
        let start = slot.id.formatted(date: .omitted, time: .shortened)
        let day = slot.id.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        let end = slot.interval.end.formatted(date: .omitted, time: .shortened)
        return Button {
            let date = slot.id.formatted(.dateTime.weekday(.wide).day().month(.wide).year())
            let board = NSPasteboard.general
            board.clearContents()
            board.setString("\(date), \(start) – \(end) (\(TimeZone.current.identifier))", forType: .string)
            copied = slot.id
        } label: {
            HStack(spacing: 10) {
                Text(day).font(.callout).foregroundStyle(.secondary)
                Text("\(start) – \(end)").font(.system(size: 15, weight: .semibold, design: .rounded))
                    .monospacedDigit().foregroundStyle(best ? Instrument.mint : Instrument.ivory)
                if best { Image(systemName: "star.fill").foregroundStyle(Instrument.mint).font(.caption) }
                Spacer()
                if copied == slot.id { Text("Copied").font(.caption) }
                Image(systemName: copied == slot.id ? "checkmark" : "doc.on.doc").foregroundStyle(.secondary)
            }
            .padding(.vertical, 10).padding(.horizontal, 12).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Copy date, time and time zone")
        .accessibilityLabel("Copy \(day), \(start) to \(end)")
    }

    private var composer: some View {
        let stopping = chat.searching && chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(spacing: 10) {
            HStack(alignment: .bottom, spacing: 10) {
                TextField("Ask for a time…", text: $chat.draft, axis: .vertical)
                    .lineLimit(1...4).textFieldStyle(.plain)
                    .font(.system(size: 14)).padding(.vertical, 5)
                    .focused($typing).autocorrectionDisabled()
                    .onKeyPress(.return, phases: .down) { event in
                        guard !event.modifiers.contains(.shift) else { return .ignored }
                        send(chat.draft)
                        return .handled
                    }
                    .onSubmit { send(chat.draft) }
                Button {
                    if stopping { chat.stop() } else { send(chat.draft) }
                } label: {
                    Image(systemName: stopping ? "stop.circle.fill" : "arrow.up.circle.fill")
                        .font(.system(size: 26)).foregroundStyle(Instrument.mint)
                }
                .disabled(!chat.searching && chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .buttonStyle(.plain)
                .accessibilityLabel(stopping ? "Stop reply" : "Send message")
            }
            .padding(.leading, 14).padding(.trailing, 9).padding(.vertical, 9)
            .background(.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 15))
            .overlay { RoundedRectangle(cornerRadius: 15).stroke(typing ? Instrument.mint.opacity(0.55) : .white.opacity(0.15)) }
            HStack(spacing: 5) {
                Image(systemName: "lock")
                Text(useAI ? "Sends masked chat, times and title hashes." : "Chat stays on this Mac.")
                    .foregroundStyle(.secondary)
                    .help("Known meeting titles, links and contact details are masked. Other words you type go to the provider.")
                Spacer(minLength: 0)
                Menu {
                    Toggle("Chat with \(provider.name)", isOn: $useAI)
                    Button("Settings…") { model.showSettings = true }
                } label: { Text(useAI ? provider.name : "Check only") }
                .menuStyle(.borderlessButton).fixedSize()
                .help("Choose AI chat or Check only")
            }
            .font(.caption)
        }
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 14)
    }

    private func send(_ text: String) {
        chat.send(text, provider: useAI ? provider : nil, privateTerms: useAI ? model.schedulerRedactions : []) { window in
            try model.availability(in: window)
        }
        typing = true
    }
}

private struct InputPreview: View {
    let prompt: String
    @State private var visible = false

    var body: some View {
        Button("AI input") { visible = true }
            .buttonStyle(.link)
            .popover(isPresented: $visible) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("AI input").font(.headline)
                    ScrollView {
                        Text(verbatim: prompt).font(.system(.callout, design: .monospaced))
                            .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(height: 300)
                }
                .frame(width: 350, alignment: .leading).padding()
            }
    }
}
