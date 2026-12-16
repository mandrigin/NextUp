import AppKit
import IOKit.ps
import IOKit.pwr_mgt
import Observation

@MainActor @Observable
final class PowerKeeper {
    private(set) var onAC = false
    private(set) var systemHeld = false
    private(set) var displayHeld = false
    private var systemID: IOPMAssertionID = 0
    private var displayID: IOPMAssertionID = 0
    private var source: CFRunLoopSource?
    private var timer: Timer?
    var showingAgenda = false { didSet { update() } }

    var status: String {
        if !onAC { return "On battery · Normal sleep" }
        if !systemHeld { return "Couldn’t prevent idle sleep" }
        if showingAgenda && !displayHeld { return "Display may sleep" }
        return "Awake on AC"
    }

    func start() {
        guard timer == nil else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        source = IOPSNotificationCreateRunLoopSource({ pointer in
            guard let pointer else { return }
            MainActor.assumeIsolated {
                Unmanaged<PowerKeeper>.fromOpaque(pointer).takeUnretainedValue().update()
            }
        }, context)?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        update()
    }

    private nonisolated static func externalPower() -> Bool {
        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() {
            return type as String == kIOPSACPowerValue
        }
        return false
    }

    private let powerSource: () -> Bool
    private let assertion: (Bool, inout IOPMAssertionID, String, String) -> Bool

    init(powerSource: @escaping () -> Bool = PowerKeeper.externalPower,
         assertion: @escaping (Bool, inout IOPMAssertionID, String, String) -> Bool = PowerKeeper.hold) {
        self.powerSource = powerSource
        self.assertion = assertion
    }

    func update() {
        onAC = powerSource()
        systemHeld = assertion(onAC, &systemID, "PreventUserIdleSystemSleep", "NextUp keeps background work awake on AC")
        displayHeld = assertion(onAC && showingAgenda, &displayID, "PreventUserIdleDisplaySleep", "NextUp Guard Mode on AC")
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let source { CFRunLoopSourceInvalidate(source) }
        source = nil
        systemHeld = assertion(false, &systemID, "", "")
        displayHeld = assertion(false, &displayID, "", "")
    }

    private nonisolated static func hold(_ enabled: Bool, _ id: inout IOPMAssertionID, _ kind: String, _ reason: String) -> Bool {
        if !enabled {
            if id != 0 { IOPMAssertionRelease(id) }
            id = 0
            return false
        }
        if id != 0 { return true }
        let status = IOPMAssertionCreateWithName(kind as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), reason as CFString, &id)
        if status != kIOReturnSuccess { id = 0 }
        return id != 0
    }
}
