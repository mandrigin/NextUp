import SwiftUI

/// Chat only selects a local event. No link, account or Google event ID
/// from the model can reach a browser or the calendar API.
struct MeetingActionCard: View {
    @Environment(AppModel.self) private var model
    let target: AIConversation.Target

    var body: some View {
        let matches = model.meetings.filter {
            $0.start == target.start && $0.title == target.title && $0.end > .now
        }
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: target.title).font(.headline)
            Text(target.start.formatted(date: .abbreviated, time: .shortened))
            if matches.count == 1, let meeting = matches.first {
                Text(verbatim: meeting.account).foregroundStyle(.secondary)
                if target.kind == .join, let link = meeting.access?.join {
                    Button("Join in Chrome", systemImage: "video.fill") { model.open(link, for: meeting) }
                        .buttonStyle(.borderedProminent)
                } else if target.kind != .join && meeting.canRespond {
                    let label = target.kind.proposal.map { "Review “\($0.action)”…" } ?? "Respond…"
                    Button(label, systemImage: "envelope") { model.review(meeting, proposal: target.kind.proposal) }
                        .buttonStyle(.borderedProminent)
                } else {
                    Text(target.kind == .join ? "No supported video link found." : "No personal invitation found.")
                        .foregroundStyle(.secondary)
                    if let page = meeting.access?.calendar {
                        Button("Open in Google Calendar") { model.open(page, for: meeting) }
                    }
                }
            } else {
                Text("This meeting changed. Check the agenda.").foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14).background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
        .disabled(model.dim.active)
    }
}

struct ChromeProfilePicker: View {
    @Environment(AppModel.self) private var model
    let account: String

    var body: some View {
        let active = model.chromeProfile(for: account)
        Picker("Chrome profile", selection: Binding(
            get: { model.profileChoice(for: account) },
            set: { model.chooseProfile($0, for: account) }
        )) {
            Text("Automatic").tag("")
            ForEach(model.chromeProfiles) { profile in Text(profile.label).tag(profile.id) }
        }
        .pickerStyle(.menu)
        .help(active.map { "Chrome will use \($0.label)" } ?? "Choose a profile for this Google account")
    }
}

struct MeetingMenuButton: View {
    @Environment(AppModel.self) private var model
    let meeting: Meeting

    var body: some View {
        if !model.dim.active {
            Menu { MeetingTitleMenu(meeting: meeting) } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Instrument.ivory)
                    .frame(width: 26, height: 22)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .background(.white.opacity(0.07), in: Capsule())
            .accessibilityLabel("Actions for \(meeting.title)")
            .help("Meeting actions · \(meeting.title)")
            .layoutPriority(2)
        }
    }
}

struct MeetingPanel: View {
    @Environment(AppModel.self) private var model
    let request: MeetingPanelRequest
    @State private var response: RSVP?
    @State private var allowed: Bool?
    @State private var sending = false
    @State private var sent = false
    @State private var failure: String?
    private var meeting: Meeting { request.meeting }

    init(request: MeetingPanelRequest) {
        self.request = request
        _response = State(initialValue: request.proposal)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label(request.destination == nil ? "Respond to invitation" : "Open in Chrome",
                      systemImage: request.destination == nil ? "envelope" : "video")
                    .font(.headline).foregroundStyle(Instrument.mint)
                Spacer()
                Button { model.meetingPanel = nil } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain).keyboardShortcut(.cancelAction).disabled(sending || model.isSigningIn)
                    .accessibilityLabel("Close")
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: meeting.title).font(.title2.bold()).lineLimit(3)
                Text("\(meeting.start.formatted(date: .abbreviated, time: .shortened)) – \(meeting.end.formatted(date: .omitted, time: .shortened))")
                Label(meeting.account, systemImage: "person.crop.circle").foregroundStyle(.secondary)
            }
            Divider()
            if let url = request.destination {
                Text("Choose the Chrome profile to use for this calendar account. NextUp will remember your choice.")
                ChromeProfilePicker(account: meeting.account)
                if model.chromeProfiles.isEmpty {
                    Text("No Chrome profiles found. Open Google Chrome and sign in first.").foregroundStyle(Instrument.amber)
                }
                HStack {
                    Spacer()
                    Button("Open \(url.host ?? "meeting")") { model.open(url, for: meeting) }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.chromeProfile(for: meeting.account) == nil)
                }
            } else if sent {
                Label("Response confirmed by Google", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Instrument.mint)
                HStack { Spacer(); Button("Done") { model.meetingPanel = nil }.keyboardShortcut(.defaultAction) }
            } else {
                invitation
            }
            if let failure { Text(failure).foregroundStyle(Instrument.amber).fixedSize(horizontal: false, vertical: true) }
        }
        .padding(24)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
        .interactiveDismissDisabled(sending || model.isSigningIn)
        .task(id: model.isSigningIn) {
            guard !model.isSigningIn, request.destination == nil, meeting.canRespond else { return }
            failure = nil
            do { allowed = try await model.canReply(to: meeting) }
            catch { failure = "Couldn’t check your Google permissions. Try again after refreshing." }
        }
    }

    @ViewBuilder private var invitation: some View {
        if meeting.canRespond {
            HStack(spacing: 8) {
                ForEach([RSVP.accepted, .tentative, .declined], id: \.self) { choice in
                    Button { response = choice } label: {
                        HStack(spacing: 6) {
                            if response == choice { Image(systemName: "checkmark") }
                            Text(choice.action)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 9)
                        .foregroundStyle(response == choice ? Instrument.mint : .primary)
                        .background(response == choice ? Instrument.mint.opacity(0.16) : .white.opacity(0.08),
                                    in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(response == choice ? .isSelected : [])
                }
            }
            .disabled(sending || model.isSigningIn)
            if model.isSigningIn {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Waiting for Google…")
                    Spacer()
                    Button("Cancel") { model.cancelSignIn() }
                }
            } else if allowed == false {
                Text("Google’s permission covers viewing, creating, editing and deleting events on calendars you own. NextUp uses it only for your chosen RSVP. Connecting won’t send a reply.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if let notice = model.notice { Text(notice).foregroundStyle(Instrument.amber) }
                Button("Allow responses with Google…") { model.signIn(forRepliesTo: meeting.account) }
                    .buttonStyle(.borderedProminent)
            } else if allowed == true {
                Text("This sends your response to the organizer for this occurrence only.")
                    .foregroundStyle(.secondary)
                HStack {
                    if sending { ProgressView().controlSize(.small) }
                    Spacer()
                    Button(response.map { "Send “\($0.action)”" } ?? "Send response") {
                        guard let response, !sending else { return }
                        sending = true
                        failure = nil
                        Task {
                            defer { sending = false }
                            do {
                                try await model.respond(to: meeting, with: response)
                                sent = true
                            } catch let error as InvitationError {
                                failure = error.localizedDescription
                            } catch {
                                failure = "Couldn’t confirm the response. Check Google Calendar before retrying."
                            }
                        }
                    }
                    .buttonStyle(.borderedProminent).tint(response == .declined ? .red : .accentColor)
                    .disabled(sending || response == nil || response == meeting.response)
                }
            } else if failure == nil {
                ProgressView().controlSize(.small)
            }
        } else {
            Text("Open the invitation in Google Calendar to check your response.")
        }
        if let page = meeting.access?.calendar {
            Button("Open in Google Calendar ↗") { model.open(page, for: meeting) }
                .buttonStyle(.link).disabled(sending || model.isSigningIn)
        }
    }
}
