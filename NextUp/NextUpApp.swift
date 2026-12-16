import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var dim: DimMode?

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if let dim, dim.guarded {
            dim.leave()
            return .terminateCancel
        }
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        dim?.stopVibration()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

#if !SCREENSHOT
@main
#endif
struct NextUpApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel()

    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("NextUp", id: "agenda") {
            RootView()
                .environment(model)
                .task { delegate.dim = model.dim; await model.start() }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1120, height: 760)
        .commands {
            CommandGroup(after: .toolbar) {
                Button(model.dim.active ? "Leave Dim Mode" : "Dim Mode") {
                    if model.dim.active { model.dim.leave() } else { model.dim.enter(model) }
                }
                .keyboardShortcut("d")
                .disabled(model.screen != .meetings)
                Button("Guarded Dim Mode…") { model.showGuard = true }
                    .keyboardShortcut("d", modifiers: [.command, .shift])
                    .disabled(model.dim.active || model.screen != .meetings || model.isSigningIn)
                Button("Display Settings…") { model.showSettings = true }
                    .keyboardShortcut(",")
                    .disabled(model.dim.active)
            }
        }

        MenuBarExtra {
            Text(model.power.status)
            Text("Lock your Mac with ⌃⌘Q")
            Divider()
            Button("Show NextUp") {
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: "agenda")
            }
            .disabled(model.dim.guarded)
            Button("Quit NextUp") { NSApp.terminate(nil) }
        } label: {
            Image(systemName: model.power.systemHeld ? "cup.and.saucer.fill" : "cup.and.saucer")
                .accessibilityLabel("NextUp · " + model.power.status)
                .task { delegate.dim = model.dim; await model.start() }
        }
    }
}

struct WindowAccessor: NSViewRepresentable {
    let alwaysOnTop: Bool

    func makeNSView(context: Context) -> NSWindowObservingView { NSWindowObservingView() }

    func updateNSView(_ nsView: NSWindowObservingView, context: Context) {
        nsView.alwaysOnTop = alwaysOnTop
    }
}

final class NSWindowObservingView: NSView {
    var alwaysOnTop = false {
        didSet { if oldValue != alwaysOnTop { applyLevel() } }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        applyLevel()
    }

    private func applyLevel() {
        guard let window else { return }
        window.level = alwaysOnTop ? .floating : .normal
        window.collectionBehavior = alwaysOnTop ? [.canJoinAllSpaces, .fullScreenAuxiliary] : []
    }
}

@MainActor
enum ClientFilePicker {
    static func pick() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "Choose the OAuth client JSON downloaded from Google Cloud"
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }
}

extension Color {
    init(hex: String) {
        var text = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        if text.count == 6 { text += "FF" }
        var value: UInt64 = 0
        guard text.count == 8, Scanner(string: text).scanHexInt64(&value) else {
            self = .gray
            return
        }
        self.init(
            .sRGB,
            red: Double((value >> 24) & 0xFF) / 255,
            green: Double((value >> 16) & 0xFF) / 255,
            blue: Double((value >> 8) & 0xFF) / 255,
            opacity: Double(value & 0xFF) / 255
        )
    }
}
