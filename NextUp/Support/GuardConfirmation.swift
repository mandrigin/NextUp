import AppKit
import Observation

/// This preference only controls entry. Leaving always requires authentication.
@MainActor @Observable
final class GuardConfirmation {
    private static let key = "skipGuardConfirmation"
    private let defaults: UserDefaults
    var askBeforeStarting: Bool {
        didSet { defaults.set(!askBeforeStarting, forKey: Self.key) }
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        askBeforeStarting = !defaults.bool(forKey: Self.key)
    }

    func request(in window: NSWindow, start: @escaping @MainActor () -> Bool) {
        guard window.attachedSheet == nil else { return }
        guard askBeforeStarting else {
            _ = start()
            return
        }
        let alert = NSAlert()
        alert.messageText = "Start Guard Mode?"
        alert.informativeText = """
        NextUp covers all displays, mutes audio and limits app switching. Press Esc and use Touch ID or your Mac password to leave.

        Your Mac stays unlocked and meeting details can appear. Use ⌃⌘Q to lock your Mac.
        """
        alert.addButton(withTitle: "Start Guard")
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Don’t ask again"
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            let skip = alert.suppressionButton?.state == .on
            if start() && skip { self?.askBeforeStarting = false }
        }
    }
}
