import AppKit
import IOKit.ps
import IOKit.pwr_mgt
import Observation

enum PowerSupply {
    case battery, external, charging

    static func current() -> PowerSupply {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue(),
              type as String == kIOPSACPowerValue else { return .battery }

        // A desktop, a full battery and charging on hold all have AC without charging.
        guard let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else {
            return .external
        }
        for source in sources {
            guard let details = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  details[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
            if details[kIOPSIsChargingKey] as? Bool == true { return .charging }
        }
        return .external
    }
}

@MainActor @Observable
final class PowerKeeper {
    private static let batteryKey = "keepAwakeOnBattery"
    private let defaults: UserDefaults
    var keepAwakeOnBattery: Bool {
        didSet {
            defaults.set(keepAwakeOnBattery, forKey: Self.batteryKey)
            update()
        }
    }

    private(set) var supply = PowerSupply.battery
    private var shouldStayAwake: Bool { supply != .battery || keepAwakeOnBattery }
    private(set) var systemHeld = false
    private(set) var displayHeld = false
    private var systemID: IOPMAssertionID = 0
    private var displayID: IOPMAssertionID = 0
    private var source: CFRunLoopSource?
    private var timer: Timer?
    var showingAgenda = false { didSet { update() } }

    var status: String {
        if !shouldStayAwake { return "On battery · Normal sleep" }
        if !systemHeld { return "Couldn’t prevent idle sleep" }
        if showingAgenda && !displayHeld { return "Display may sleep" }
        return supply == .battery ? "Awake on battery" : "Awake on AC"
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

    private let powerSource: () -> PowerSupply
    private let assertion: (Bool, inout IOPMAssertionID, String, String) -> Bool

    init(defaults: UserDefaults = .standard, powerSource: @escaping () -> PowerSupply = PowerSupply.current,
         assertion: @escaping (Bool, inout IOPMAssertionID, String, String) -> Bool = PowerKeeper.hold) {
        self.defaults = defaults
        keepAwakeOnBattery = defaults.bool(forKey: Self.batteryKey)
        self.powerSource = powerSource
        self.assertion = assertion
    }

    func update() {
        let current = powerSource()
        if current != supply { supply = current }
        systemHeld = assertion(shouldStayAwake, &systemID, "PreventUserIdleSystemSleep", "NextUp keeps background work awake")
        displayHeld = assertion(shouldStayAwake && showingAgenda, &displayID, "PreventUserIdleDisplaySleep", "NextUp Guard Mode")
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
