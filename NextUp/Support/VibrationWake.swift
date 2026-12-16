import Foundation
import IOKit.hid

/// Map the room's wide range of illuminance to a gradual red → amber → white transition.
struct AmbientLight: Equatable {
    private(set) var level: Double?

    mutating func update(lux: Double?) {
        guard let lux, lux.isFinite, lux >= 0 else { level = nil; return }
        let target = log10(min(500, max(5, lux)) / 5) / 2
        // Ignore small fluctuations, but always let the endpoints settle exactly.
        guard let old = level, abs(old - target) > 0.025 else {
            if level == nil || target == 0 || target == 1 { level = target }
            return
        }
        level = old + 0.55 * (target - old)
    }

    var brightness: Double { 0.30 + 0.50 * (level ?? 0.5) }

    var rgb: SIMD3<Double>? {
        guard let level else { return nil }
        // Increase green before blue to keep intermediate shades warm.
        return SIMD3(1, min(1, level * 1.35), max(0, 2 * level - 1))
    }
}

struct VibrationWake {
    private var until = 0.0
    mutating func trigger(at time: Double, delay: Int) {
        until = time + Double(delay)
    }

    func intensity(at time: Double, scheduled: Double, light: AmbientLight) -> Double {
        time < until ? max(scheduled, light.brightness) : scheduled
    }

    func remaining(at time: Double) -> Double { max(0, until - time) }
}

/// Reject isolated weak bumps. A firm tap or two separate footfalls wake the
/// display. Keep only a running gravity estimate and the last impact times.
struct VibrationDetector {
    private var gravity: SIMD3<Double>?
    private var lastImpact = -Double.infinity
    private var firstStep: Double?
    private var cooldown = 0.0

    mutating func observe(_ sample: SIMD3<Double>, at time: Double) -> Bool {
        let power = (sample * sample).sum()
        guard (0.25...2.25).contains(power) else { return false }
        let base = gravity ?? sample
        let delta = sample - base
        gravity = base + delta * 0.09
        let squared = (delta * delta).sum()
        guard time >= cooldown, squared >= 0.0035 * 0.0035 else { return false }
        let separate = time - lastImpact > 0.14
        lastImpact = time
        if squared < 0.012 * 0.012 {
            guard separate else { return false }
            guard let firstStep, time - firstStep <= 1.25 else {
                self.firstStep = time
                return false
            }
        }
        firstStep = nil
        cooldown = time + 1
        return true
    }
}

// Apple Silicon MacBook sensors have an undocumented HID interface.
// Match only the built-in accelerometer, and read ambient light passively.
@MainActor
final class DeskSensor {
    private static let interval = 20_000 // microseconds, 50 Hz
    private let driver: io_service_t
    private let device: IOHIDDevice
    private let buffer: UnsafeMutablePointer<UInt8>
    private var detector = VibrationDetector()
    private var ownsInterval = false
    private var running = false
    private var pending = false
    private var lastReport = ProcessInfo.processInfo.systemUptime

    private static func number(_ entry: io_service_t, _ key: String) -> Int? {
        let value = IORegistryEntryCreateCFProperty(entry, key as CFString, nil, 0)?.takeRetainedValue()
        return (value as? NSNumber)?.intValue
    }

    private static func service(_ name: String, usage: Int) -> io_service_t? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(name), &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        while true {
            let entry = IOIteratorNext(iterator)
            if entry == 0 { return nil }
            if number(entry, "PrimaryUsagePage") == 0xFF00, number(entry, "PrimaryUsage") == usage {
                return entry
            }
            IOObjectRelease(entry)
        }
    }

    static var supported: Bool {
        guard let entry = service("AppleSPUHIDDevice", usage: 3) else { return false }
        defer { IOObjectRelease(entry) }
        return number(entry, "MaxInputReportSize") == 22
    }

    static var lux: Double? {
        guard let entry = service("AppleSPUHIDDriver", usage: 4) else { return nil }
        defer { IOObjectRelease(entry) }
        guard let value = number(entry, "CurrentLux"), value >= 0 else { return nil }
        return Double(value)
    }

    init?() {
        guard let entry = Self.service("AppleSPUHIDDevice", usage: 3) else { return nil }
        defer { IOObjectRelease(entry) }
        guard Self.number(entry, "MaxInputReportSize") == 22,
              let handle = IOHIDDeviceCreate(nil, entry),
              let driver = Self.service("AppleSPUHIDDriver", usage: 3) else { return nil }
        self.driver = driver
        device = handle
        buffer = .allocate(capacity: 22)
    }

    func start() -> Bool {
        guard !running, let previous = Self.number(driver, "ReportInterval"),
              IOHIDDeviceOpen(device, 0) == kIOReturnSuccess else { return false }
        running = true
        IOHIDDeviceRegisterInputReportCallback(device, buffer, 22, { context, status, _, _, _, bytes, length in
            guard status == kIOReturnSuccess, length == 22, let context else { return }
            let owner = Unmanaged<DeskSensor>.fromOpaque(context).takeUnretainedValue()
            let data = UnsafeRawBufferPointer(start: bytes, count: length)
            func axis(_ offset: Int) -> Double {
                Double(Int32(littleEndian: data.loadUnaligned(fromByteOffset: offset, as: Int32.self))) / 65536
            }
            let acceleration = SIMD3(axis(6), axis(10), axis(14))
            MainActor.assumeIsolated { owner.receive(acceleration) }
        }, Unmanaged.passUnretained(self).toOpaque())
        IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        if previous == 0 {
            ownsInterval = IORegistryEntrySetCFProperty(driver, "ReportInterval" as CFString, Self.interval as CFNumber) == KERN_SUCCESS
            if !ownsInterval { stop(); return false }
        }
        return true
    }

    private func receive(_ sample: SIMD3<Double>) {
        guard running else { return }
        lastReport = ProcessInfo.processInfo.systemUptime
        if detector.observe(sample, at: lastReport) { pending = true }
    }

    func poll(at time: Double) -> Bool? {
        guard running, time - lastReport < 3 else { return nil }
        defer { pending = false }
        return pending
    }

    func stop() {
        guard running else { return }
        running = false
        IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDDeviceClose(device, 0)
        if ownsInterval, Self.number(driver, "ReportInterval") == Self.interval {
            IORegistryEntrySetCFProperty(driver, "ReportInterval" as CFString, 0 as CFNumber)
        }
        ownsInterval = false
    }

    deinit {
        MainActor.assumeIsolated {
            stop()
            buffer.deallocate()
        }
        IOObjectRelease(driver)
    }
}
