import Combine
import SwiftUI

/// The agenda window can disappear while NextUp continues to run.
@MainActor
final class DockIcon {
    private lazy var view = NSImageView()
    private lazy var housing = Bundle.main.url(forResource: "AppIcon", withExtension: "icns")
        .flatMap(NSImage.init(contentsOf:)) ?? NSApp.applicationIconImage
    private var schedule: (meetings: [Meeting], stale: Bool)?
    private var displayed: DockState?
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
            return (model.meetings, model.stale)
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
        display(state)
        guard let next = state.nextUpdate else { return }
        let tick = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        RunLoop.main.add(tick, forMode: .common)
        timer = tick
    }

    private func display(_ state: DockState?) {
        guard state != displayed else { return }
        let tile = NSApp.dockTile
        if let state, let housing {
            let renderer = ImageRenderer(content: DockFace(housing: housing, state: state))
            guard let image = renderer.nsImage else { return }
            view.image = image
            if tile.contentView !== view {
                view.frame = NSRect(origin: .zero, size: tile.size)
                view.autoresizingMask = [.width, .height]
                tile.contentView = view
            }
        } else {
            tile.contentView = nil
        }
        displayed = state
        tile.display()
    }
}

struct DockFace: View {
    let housing: NSImage
    let state: DockState

    var body: some View {
        ZStack {
            Image(nsImage: housing).resizable()
            // Match the recessed clock face in the bundled artwork on a 256 pt grid.
            ZStack {
                Circle().fill(RadialGradient(colors: [Color(hex: "232425"), Instrument.caseColor],
                                             center: .top, startRadius: 0, endRadius: 150))
                Circle().strokeBorder(.white.opacity(0.15), lineWidth: 10)
                if let countdown = state.countdown {
                    let color = countdown.live ? Instrument.mint : Instrument.amber
                    Circle().inset(by: 5).trim(from: 0, to: countdown.progress)
                        .stroke(color, lineWidth: 10)
                        .rotationEffect(.degrees(-90))
                    Text((countdown.live ? "LIVE" : "NEXT") + (countdown.unconfirmed ? "?" : ""))
                        .font(.system(size: 32, weight: .heavy, design: .rounded))
                        .foregroundStyle(Instrument.ivory)
                        .offset(y: -42)
                    Text(countdown.label)
                        .font(.system(size: 90, weight: .bold, design: .rounded))
                        .fontWidth(.condensed)
                        .lineLimit(1).minimumScaleFactor(0.35)
                        .foregroundStyle(color)
                        .frame(width: 136)
                        .offset(y: 14)
                } else {
                    Image(systemName: state.stale ? "exclamationmark" : "checkmark")
                        .font(.system(size: 90, weight: .bold, design: .rounded))
                        .foregroundStyle(state.stale ? Instrument.amber : Instrument.ivory)
                }
            }
            .frame(width: 184, height: 184)
            .position(x: 126, y: 125)
            if state.stale && state.countdown != nil {
                Image(systemName: "exclamationmark")
                    .font(.system(size: 40, weight: .black, design: .rounded))
                    .foregroundStyle(Instrument.caseColor)
                    .frame(width: 60, height: 60)
                    .background(Instrument.amber, in: Circle())
                    .overlay { Circle().stroke(Instrument.caseColor, lineWidth: 5) }
                    .position(x: 206, y: 203)
            }
        }
        .frame(width: 256, height: 256)
    }
}
