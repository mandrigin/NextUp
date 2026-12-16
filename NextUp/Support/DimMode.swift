import AppKit
import AVFoundation
import SwiftUI
import LocalAuthentication

private final class AgendaWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

@MainActor @Observable
final class DimMode {
    private(set) var guarded = false
    private(set) var authenticating = false
    private(set) var unlockMessage: String?
    private var covers: [NSWindow] = []
    private var oldPresentation: NSApplication.PresentationOptions = []
    private let lockMonitor: LockMonitor
    private var systemLocked = false
    private(set) var active = false
    private(set) var awake = true
    private(set) var cameraStatus: String?
    private(set) var requesting = false
    private(set) var cameraEnabled: Bool
    var threshold: Int { didSet { defaults.set(threshold, forKey: "motionThreshold") } }
    var idleSeconds: Int { didSet { defaults.set(idleSeconds, forKey: "idleSeconds") } }
    var leadMinutes: Int { didSet { defaults.set(leadMinutes, forKey: "leadMinutes") } }
    var faint: Bool { didSet { defaults.set(faint, forKey: "faint") } }

    var vibrationEnabled: Bool {
        didSet {
            defaults.set(vibrationEnabled, forKey: "vibrationWake")
            vibrationUnavailable = false
            if !vibrationEnabled { stopVibration() }
        }
    }
    private(set) var vibrationUnavailable = false
    private(set) var light = AmbientLight()
    private(set) var vibration = VibrationWake()
    @ObservationIgnored private var sensor: DeskSensor?
    @ObservationIgnored private var lastLightCheck = -Double.infinity
    private var screenSleeping = false
    private var sessionInactive = false

    private let defaults: UserDefaults
    private let power: PowerKeeper
    private var camera: CameraWake?
    private var generation = 0
    private var overlay: NSWindow?
    private var idleTimer: Timer?
    private var monitor: Any?
    private var lastWake = 0.0
    @ObservationIgnored private var countdown = IdleCountdown()
    private(set) var dimProgress: Double?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    init(defaults: UserDefaults, power: PowerKeeper, lockMonitor: LockMonitor) {
        self.lockMonitor = lockMonitor
        self.defaults = defaults
        self.power = power
        vibrationEnabled = defaults.bool(forKey: "vibrationWake")
        cameraEnabled = defaults.bool(forKey: "cameraWake")
        threshold = defaults.object(forKey: "motionThreshold") as? Int ?? 22
        idleSeconds = defaults.object(forKey: "idleSeconds") as? Int ?? 15
        leadMinutes = defaults.object(forKey: "leadMinutes") as? Int ?? 30
        faint = defaults.bool(forKey: "faint")
    }

    func enableCamera(_ enabled: Bool) async {
        requesting = true
        defer { requesting = false }
        cameraStatus = nil
        cameraEnabled = enabled
        if enabled, !(await AVCaptureDevice.requestAccess(for: .video)) {
            cameraEnabled = false
            cameraStatus = "Allow NextUp in System Settings → Privacy & Security → Camera."
        }
        defaults.set(cameraEnabled, forKey: "cameraWake")
    }

    func enter(_ model: AppModel, guarded protect: Bool = false) {
        guard !active, !model.showSettings, !model.isSigningIn, model.screen == .meetings,
              let screen = NSApp.mainWindow?.screen ?? NSScreen.main else { return }
        if protect && !LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) {
            model.notice = "Set up a Mac password to use Guarded Dim Mode."
            return
        }
        model.showCalendars = false
        guarded = protect
        unlockMessage = nil
        let window = AgendaWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false, screen: nil)
        window.isReleasedWhenClosed = false
        window.backgroundColor = .black
        window.isOpaque = true
        window.hasShadow = false
        window.level = protect ? .statusBar : .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.contentView = NSHostingView(rootView: DimOverlayView().environment(model).preferredColorScheme(.dark))
        window.setFrame(screen.frame, display: true)
        overlay = window
        active = true
        vibrationUnavailable = false
        screenSleeping = false
        sessionInactive = false
        updateLight()
        wake()
        NSApp.activate(ignoringOtherApps: true)
        if guarded {
            oldPresentation = NSApp.presentationOptions
            NSApp.presentationOptions = [.hideDock, .hideMenuBar, .disableProcessSwitching, .disableForceQuit, .disableHideApplication]
            lockMonitor.setGuarded(true)
            coverDisplays()
        }
        window.makeKeyAndOrderFront(nil)
        power.showingAgenda = true
        if cameraEnabled { startCamera() }
        idleTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel]) { [weak self] event in
            let momentum = event.type == .scrollWheel && !event.momentumPhase.isEmpty
            if momentum { return event }
            let escape = event.type == .keyDown && event.keyCode == 53
            let command = event.modifierFlags.contains(.command)
            let systemLock = command && event.modifierFlags.contains(.control) && event.keyCode == 12
            let exitShortcut = command && [12, 13, 2].contains(event.keyCode)
            let consume = MainActor.assumeIsolated {
                guard let self, self.active else { return false }
                if self.guarded && systemLock { return false }
                if escape || (self.guarded && exitShortcut) {
                    self.leave()
                    return true
                }
                let asleep = !self.awake
                self.wake()
                return (self.guarded && command) || (asleep && !command)
            }
            return consume ? nil : event
        }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            observe(workspace, name)
        }
        if guarded {
            for name in [NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
                observe(workspace, name)
            }
        }
        for name in [NSApplication.didHideNotification, NSApplication.didResignActiveNotification, NSApplication.didChangeScreenParametersNotification] {
            observe(.default, name)
        }
        observe(.default, NSWindow.willCloseNotification, object: window)

    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, object: Any? = nil) {
        let token = center.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if !self.guarded { self.leave() }
                else {
                    switch name {
                    case NSApplication.didChangeScreenParametersNotification: self.coverDisplays()
                    case NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification:
                        self.screenSleeping = true
                        self.stopVibration()
                    case NSWorkspace.screensDidWakeNotification: self.screenSleeping = false
                    case NSWorkspace.sessionDidResignActiveNotification:
                        self.sessionInactive = true
                        self.stopVibration()
                    case NSWorkspace.sessionDidBecomeActiveNotification: self.sessionInactive = false
                    default: break
                    }
                }
            }
        }
        observers.append((center, token))
    }

    private func coverDisplays() {
        guard let overlay, let target = overlay.screen ?? NSScreen.main else { return }
        overlay.setFrame(target.frame, display: true)
        let old = covers
        covers = NSScreen.screens.filter { $0 != target }.map { screen in
            let shield = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            shield.isReleasedWhenClosed = false
            shield.backgroundColor = .black
            shield.isOpaque = true
            shield.level = .statusBar
            shield.collectionBehavior = overlay.collectionBehavior
            shield.setFrame(screen.frame, display: true)
            shield.orderFrontRegardless()
            return shield
        }
        for shield in old { shield.orderOut(nil) }
    }

    func systemLockChanged(_ locked: Bool) {
        systemLocked = locked
        guard active else { return }
        if locked {
            if !guarded { leave(); return }
            stopVibration()
            stopCamera()
            power.showingAgenda = false
        } else {
            power.showingAgenda = true
            wake()
            if cameraEnabled && camera == nil { startCamera() }
        }
    }

    private func stopCamera() {
        generation += 1
        camera?.stop()
        camera = nil
        cameraStatus = nil
    }

    private func startCamera() {
        generation += 1
        let id = generation
        cameraStatus = "Starting camera…"
        camera = CameraWake(threshold: threshold) { [weak self] event in
            guard let self, self.active, self.generation == id else { return }
            switch event {
            case .motion: self.wake()
            case .ready: self.cameraStatus = "Motion wake on"
            case .unavailable:
                self.generation += 1
                self.camera?.stop()
                self.camera = nil
                self.cameraStatus = "Camera unavailable · Move or type to wake"
                self.wake()
            }
        }
        camera?.start()
    }

    func updateLight() {
        let time = ProcessInfo.processInfo.systemUptime
        guard !systemLocked, !screenSleeping, !sessionInactive, time - lastLightCheck >= 1 else { return }
        lastLightCheck = time
        var next = light
        next.update(lux: DeskSensor.lux)
        if light != next { light = next }
    }

    func stopVibration() {
        guard let sensor else { return }
        sensor.stop()
        self.sensor = nil
        vibration = VibrationWake()
        dimProgress = nil
    }

    private func checkVibration(at time: Double) {
        guard vibrationEnabled, !vibrationUnavailable, !awake, !authenticating,
              !systemLocked, !screenSleeping, !sessionInactive else { return }
        if sensor == nil {
            guard let reader = DeskSensor(), reader.start() else {
                vibrationUnavailable = true
                return
            }
            sensor = reader
        }
        guard let triggered = sensor?.poll(at: time) else {
            stopVibration()
            vibrationUnavailable = true
            return
        }
        if triggered { vibration.trigger(at: time, delay: idleSeconds) }
        dimProgress = IdleCountdown.progress(remaining: vibration.remaining(at: time), delay: idleSeconds)
    }

    func dimNow() {
        guard active, !authenticating else { return }
        countdown.dimNow(at: ProcessInfo.processInfo.systemUptime)
        dimProgress = nil
        awake = false
        NSCursor.setHiddenUntilMouseMoves(true)
    }

    private func wake() {
        stopVibration()
        countdown.wake()
        dimProgress = authenticating ? nil : 1
        awake = true
        lastWake = ProcessInfo.processInfo.systemUptime
        NSCursor.setHiddenUntilMouseMoves(false)
    }

    private func tick() {
        updateLight()
        let uptime = ProcessInfo.processInfo.systemUptime
        let idle = min(IdleMonitor.secondsSinceLastInput(), uptime - lastWake)
        let remaining = countdown.remaining(at: uptime, idle: idle, delay: idleSeconds)
        let newValue = authenticating || remaining > 0
        if newValue != awake {
            if newValue { stopVibration() } else { dimProgress = nil }
            awake = newValue
            NSCursor.setHiddenUntilMouseMoves(!awake)
        }
        if awake {
            dimProgress = authenticating ? nil : IdleCountdown.progress(remaining: remaining, delay: idleSeconds)
        } else {
            checkVibration(at: uptime)
        }
    }

    func leave() {
        guard active else { return }
        guard guarded else { finish(); return }
        guard !authenticating, !systemLocked else { return }
        authenticating = true
        unlockMessage = nil
        wake()
        let context = LAContext()
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Leave Guarded Dim Mode") { [weak self] success, _ in
            Task { @MainActor in
                guard let self else { return }
                self.authenticating = false
                if success && !self.systemLocked {
                    self.finish()
                } else {
                    self.unlockMessage = "Still guarded · Press Esc to try again"
                    self.wake()
                }
            }
        }
    }

    private func finish() {
        active = false
        screenSleeping = false
        sessionInactive = false
        stopVibration()
        if guarded {
            guarded = false
            NSApp.presentationOptions = oldPresentation
            for cover in covers { cover.orderOut(nil) }
            covers = []
            lockMonitor.setGuarded(false)
        }
        stopCamera()
        idleTimer?.invalidate()
        idleTimer = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        for (center, token) in observers { center.removeObserver(token) }
        observers.removeAll()
        power.showingAgenda = false
        NSCursor.setHiddenUntilMouseMoves(false)
        overlay?.orderOut(nil)
        overlay?.contentView = nil
        overlay = nil
    }
}
