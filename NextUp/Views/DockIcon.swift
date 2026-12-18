import Combine
import AppKit
import Observation

/// The agenda window can disappear while NextUp continues to run.
@MainActor
final class DockIcon {
    private lazy var view = NSImageView()
    private var schedule: (meetings: [Meeting], stale: Bool, supply: PowerSupply)?
    private var displayed: DockFace?
    private var timer: Timer?
    private var clockChanges: AnyCancellable?

    func start(_ model: AppModel) {
        clockChanges = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .merge(with: NotificationCenter.default.publisher(for: .NSSystemClockDidChange))
            .sink { [weak self] _ in Task { @MainActor in self?.update() } }
        observe(model)
    }

    private func observe(_ model: AppModel) {
        schedule = withObservationTracking {
            guard model.screen == .meetings,
                  !(model.verifying && model.lastUpdated == nil),
                  model.stale || !model.selectedCalendars.isEmpty else { return nil }
            return (model.meetings, model.stale, model.power.supply)
        } onChange: { [weak self, weak model] in
            Task { @MainActor in
                if let model { self?.observe(model) }
            }
        }
        update()
    }

    private func update() {
        timer?.invalidate()
        guard let schedule else { return display(nil) }
        let state = DockState(meetings: schedule.meetings, now: .now, stale: schedule.stale)
        display(DockFace(state: state, supply: schedule.supply))
        guard let next = state.nextUpdate else { return }
        let tick = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        RunLoop.main.add(tick, forMode: .common)
        timer = tick
    }

    private func display(_ face: DockFace?) {
        guard face != displayed else { return }
        let tile = NSApp.dockTile
        if let face {
            guard let image = face.image() else { return }
            view.image = NSImage(cgImage: image, size: tile.size)
            if tile.contentView !== view {
                view.frame = NSRect(origin: .zero, size: tile.size)
                view.autoresizingMask = [.width, .height]
                tile.contentView = view
            }
        } else {
            tile.contentView = nil
        }
        displayed = face
        tile.display()
    }
}
