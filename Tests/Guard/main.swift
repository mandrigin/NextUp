import AppKit

// Exercise the actual sheet offscreen. The start callback never opens an
// overlay, changes presentation options, mutes audio or prompts for Touch ID.
_ = NSApplication.shared
let suite = "NextUp.guard.test." + UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
defer { defaults.removePersistentDomain(forName: suite) }
let window = NSWindow(contentRect: NSRect(x: -30000, y: -30000, width: 800, height: 600),
                      styleMask: [.titled], backing: .buffered, defer: false)
window.animationBehavior = .none
let confirmation = GuardConfirmation(defaults: defaults)
var starts = 0

@MainActor func checkbox(in view: NSView) -> NSButton? {
    if let button = view as? NSButton, button.title == "Don’t ask again" { return button }
    for child in view.subviews {
        if let match = checkbox(in: child) { return match }
    }
    return nil
}

@MainActor func respond(_ response: NSApplication.ModalResponse, skip: Bool, canStart: Bool = true) {
    confirmation.request(in: window) { starts += 1; return canStart }
    RunLoop.main.run(until: .now.addingTimeInterval(0.4))
    guard let sheet = window.attachedSheet, let root = sheet.contentView,
          let toggle = checkbox(in: root) else { fatalError("Missing Guard confirmation checkbox") }
    precondition(toggle.state == .off, "Previous cancelled choice must not stick")
    toggle.state = skip ? .on : .off
    window.endSheet(sheet, returnCode: response)
    RunLoop.main.run(until: .now.addingTimeInterval(0.4))
    precondition(window.attachedSheet == nil)
}

precondition(confirmation.askBeforeStarting)
respond(.alertSecondButtonReturn, skip: true)
precondition(starts == 0 && confirmation.askBeforeStarting, "Cancel must not start or suppress")
respond(.alertFirstButtonReturn, skip: true, canStart: false)
precondition(starts == 1 && confirmation.askBeforeStarting, "Failed start must not suppress")
respond(.alertFirstButtonReturn, skip: false)
precondition(starts == 2 && confirmation.askBeforeStarting, "Unchecked start must ask next time")
respond(.alertFirstButtonReturn, skip: true)
precondition(starts == 3 && !confirmation.askBeforeStarting)
let relaunch = GuardConfirmation(defaults: defaults)
relaunch.request(in: window) { starts += 1; return true }
precondition(window.attachedSheet == nil && starts == 4, "Relaunch must respect direct entry")
relaunch.askBeforeStarting = true
precondition(GuardConfirmation(defaults: defaults).askBeforeStarting, "Settings can restore the prompt")
print("ok    Guard confirmation, cancellation, failed start, persistence and reset")
