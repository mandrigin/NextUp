import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("alwaysOnTop") private var alwaysOnTop = false

    var body: some View {
        @Bindable var model = model
        ZStack {
            Instrument.caseColor.ignoresSafeArea()
            switch model.screen {
            case .setup: ScrollView { SetupView() }
            case .signIn: ScrollView { SignInView() }
            case .meetings: MeetingsView()
            }
        }
        .preferredColorScheme(.dark)
        .frame(minWidth: 760, minHeight: 520)
        .background(WindowAccessor(alwaysOnTop: alwaysOnTop))
        .sheet(isPresented: $model.showSettings) { DisplaySettings().environment(model) }
        .alert("Start Guarded Dim Mode?", isPresented: $model.showGuard) {
            Button("Cancel", role: .cancel) {}
            Button("Start Guard") {
                Task { @MainActor in
                    await Task.yield()
                    model.dim.enter(model, guarded: true)
                }
            }
        } message: {
            Text("NextUp covers all displays, mutes audio and blocks app switching and quitting. Press Esc and authenticate with Touch ID or your Mac password to exit.\n\nMeeting details stay visible. This deters casual access. Use ⌃⌘Q for a secure macOS lock.")
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            if !model.dim.guarded { model.dim.leave() }
            model.power.stop()
        }
    }
}

struct SetupView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 30) {
            Text("Connect Google Calendar")
                .font(.system(size: 46, weight: .bold, design: .rounded))
            VStack(alignment: .leading, spacing: 22) {
                Step(number: 1, text: "Create a Google Cloud project (or pick one) and enable the **Calendar API**.", link: ("Open API library", "https://console.cloud.google.com/apis/library/calendar-json.googleapis.com"))
                Step(number: 2, text: "Configure the OAuth consent screen (**External**), then add your Google address as a **test user**.", link: ("Open consent screen", "https://console.cloud.google.com/apis/credentials/consent"))
                Step(number: 3, text: "Create credentials: **OAuth client ID**, application type **Desktop app**, then **Download JSON**.", link: ("Open credentials", "https://console.cloud.google.com/apis/credentials"))
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    stepNumber(4)
                    HStack(spacing: 14) {
                        Text("Pick the downloaded file.")
                        Button("Choose JSON…") {
                            if let url = ClientFilePicker.pick() { Task { await model.installClientFile(from: url) } }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }
            if let message = model.errorMessage {
                Text(message).foregroundStyle(.orange)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("NextUp only asks for read-only access to your calendars. Tokens are stored in your Keychain.")
                Text("Google may require sign-in again after seven days for external projects in Testing.")
                Text("The file is copied to `\(ClientFile.installedLocation.path.abbreviatingWithTilde)`.")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .frame(maxWidth: 640, alignment: .leading)
            HStack {
                Button("Already placed the file? Check again") { Task { await model.lookupClient() } }
            }
            .controlSize(.small)
        }
        .padding(56)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func stepNumber(_ number: Int) -> some View {
        Text("\(number)")
            .font(.system(size: 17, weight: .bold, design: .rounded))
            .frame(width: 30, height: 30)
            .background(Circle().fill(Color.white.opacity(0.12)))
    }

}

private struct Step: View {
    let number: Int
    let text: String
    let link: (title: String, url: String)?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text("\(number)")
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .frame(width: 30, height: 30)
                .background(Circle().fill(Color.white.opacity(0.12)))
            Text(.init(text))
                .font(.system(size: 19))
                .frame(maxWidth: 480, alignment: .leading)
            Spacer(minLength: 0)
            if let link, let url = URL(string: link.url) {
                Button("\(link.title) ↗") { NSWorkspace.shared.open(url) }
            }
        }
    }
}

extension String {
    var abbreviatingWithTilde: String { (self as NSString).abbreviatingWithTildeInPath }
}

struct SignInView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 26) {
            Text("Sign in to Google Calendar")
                .font(.system(size: 46, weight: .bold, design: .rounded))
            Text("A Google sign-in page opens in your browser.\nNextUp gets read-only access; the token stays in your Keychain.")
                .font(.system(size: 19))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if model.isSigningIn {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Waiting for Google in your browser…").font(.title2)
                }
                Button("Cancel") { model.cancelSignIn() }
                Text("If the browser shows “Error 403: access_denied”, Google refused that account. Cancel, fix the consent screen, then sign in again.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            } else {
                Button { model.signIn() } label: {
                    Label("Sign in with Google", systemImage: "person.crop.circle.badge.checkmark")
                        .font(.title2.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            if let notice = model.notice {
                Text(notice).foregroundStyle(.orange).multilineTextAlignment(.center)
            }
            if let url = model.client?.consentScreenURL, let project = model.client?.projectID {
                Button("Open the consent screen of project \(project) ↗") { NSWorkspace.shared.open(url) }
                    .controlSize(.small)
            }
            Text("If Google denies access, check that your address is a test user in this project.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Button("Use a different OAuth client JSON…") {
                if let url = ClientFilePicker.pick() { Task { await model.installClientFile(from: url) } }
            }
            .controlSize(.small)
        }
        .padding(56)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
