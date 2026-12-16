import CoreAudio
import AppKit
import Foundation

protocol AudioControls {
    var outputs: Set<AudioObjectID> { get }
    func read(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32?
    func write(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector, _ value: UInt32) -> Bool
}

struct SystemAudio: AudioControls {
    static let system = AudioObjectID(kAudioObjectSystemObject)
    static let routes = [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultSystemOutputDevice]
    static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector,
            mScope: routes.contains(selector) ? kAudioObjectPropertyScopeGlobal : kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain)
    }

    var outputs: Set<AudioObjectID> {
        Set(Self.routes.compactMap { read(Self.system, $0) }.filter { $0 != kAudioObjectUnknown })
    }

    func read(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
        var address = Self.address(selector)
        var value: UInt32 = 0
        var size: UInt32 = 4
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    func write(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector, _ value: UInt32) -> Bool {
        var address = Self.address(selector)
        var value = value
        var writable: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(device, &address, &writable) == noErr, writable.boolValue else { return false }
        return AudioObjectSetPropertyData(device, &address, 0, nil, 4, &value) == noErr
    }
}

struct LockAudio {
    private struct Change {
        let selector: AudioObjectPropertySelector
        let original: UInt32
        let silent: UInt32
    }
    private var changes: [AudioObjectID: Change] = [:]
    let hardware: AudioControls

    init(hardware: AudioControls = SystemAudio()) { self.hardware = hardware }

    mutating func silence() -> Bool {
        let devices = hardware.outputs
        var success = !devices.isEmpty
        for device in devices {
            var handled = false
            for selector in [kAudioDevicePropertyMute, kAudioDevicePropertyVolumeScalar] {
                guard let current = hardware.read(device, selector) else { continue }
                // VolumeScalar is a Float32. Keep its exact bit pattern for restoration.
                let silent: UInt32 = selector == kAudioDevicePropertyMute ? 1 : 0
                if current == silent { handled = true; break }
                if hardware.write(device, selector, silent) {
                    if changes[device] == nil {
                        changes[device] = Change(selector: selector, original: current, silent: silent)
                    }
                    handled = true
                    break
                }
            }
            if !handled { success = false }
        }
        return success
    }

    mutating func restore() {
        for (device, change) in changes {
            guard hardware.read(device, change.selector) == change.silent else { continue }
            _ = hardware.write(device, change.selector, change.original)
        }
        changes.removeAll()
    }
}

@MainActor
final class LockMonitor: NSObject {
    private var audio = LockAudio()
    private var listener: AudioObjectPropertyListenerBlock?
    private var locked = false
    private var guarded = false
    var screenChanged: ((Bool) -> Void)?

    func setGuarded(_ on: Bool) {
        guarded = on
        update()
    }

    private var onFailure: (() -> Void)?

    func start(onFailure: @escaping () -> Void) {
        self.onFailure = onFailure
        let center = DistributedNotificationCenter.default()
        center.addObserver(self, selector: #selector(didLock), name: .init("com.apple.screenIsLocked"), object: nil, suspensionBehavior: .deliverImmediately)
        center.addObserver(self, selector: #selector(didUnlock), name: .init("com.apple.screenIsUnlocked"), object: nil, suspensionBehavior: .deliverImmediately)
        NotificationCenter.default.addObserver(self, selector: #selector(terminate), name: NSApplication.willTerminateNotification, object: nil)
    }

    @objc private func didLock(_ note: Notification) {
        locked = true
        update()
        screenChanged?(true)
    }

    @objc private func didUnlock(_ note: Notification) {
        locked = false
        update()
        screenChanged?(false)
    }

    private func update() {
        if !locked && !guarded { restore(); return }
        guard listener == nil else { return }
        let callback: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in self?.muteCurrentOutputs() }
        }
        listener = callback
        for route in SystemAudio.routes {
            var address = SystemAudio.address(route)
            AudioObjectAddPropertyListenerBlock(SystemAudio.system, &address, .main, callback)
        }
        muteCurrentOutputs()
    }

    private func muteCurrentOutputs() {
        if locked || guarded, !audio.silence() { onFailure?() }
    }

    @objc private func terminate(_ note: Notification) { restore() }

    private func restore() {
        if let listener {
            for route in SystemAudio.routes {
                var address = SystemAudio.address(route)
                AudioObjectRemovePropertyListenerBlock(SystemAudio.system, &address, .main, listener)
            }
        }
        listener = nil
        audio.restore()
    }
}
