import SwiftUI

/// Observe trackpad events in this window without intercepting clicks or vertical scrolling.
private final class SwipeRegion: NSView {
    var moved: (Double) -> Void = { _ in }
    var completed: () -> Void = {}
    private var monitor: Any?
    private var gesture: MeetingSwipe?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        gesture = nil
        guard window != nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard event.hasPreciseScrollingDeltas, event.momentumPhase.isEmpty else { return event }
            let point = event.locationInWindow
            let number = event.windowNumber
            let phase = event.phase
            let dx = event.scrollingDeltaX
            let dy = event.scrollingDeltaY
            let consumed = MainActor.assumeIsolated {
                self?.handle(point: point, windowNumber: number, phase: phase, dx: dx, dy: dy) ?? false
            }
            return consumed ? nil : event
        }
    }

    private func handle(point: NSPoint, windowNumber: Int, phase: NSEvent.Phase, dx: Double, dy: Double) -> Bool {
        guard windowNumber == window?.windowNumber else { return false }
        if phase.contains(.began) {
            gesture = visibleRect.contains(convert(point, from: nil)) ? MeetingSwipe() : nil
        }
        guard var current = gesture else { return false }
        if phase.contains(.cancelled) || phase.contains(.ended) {
            gesture = nil
            moved(0)
            if current.ready && !phase.contains(.cancelled) { completed() }
            return current.distance != 0
        }
        let horizontal = current.move(dx: dx, dy: dy)
        gesture = current
        if horizontal { moved(current.distance) }
        return horizontal
    }
}

private struct SwipeSensor: NSViewRepresentable {
    let moved: (Double) -> Void
    let completed: () -> Void

    func makeNSView(context: Context) -> SwipeRegion { SwipeRegion() }

    func updateNSView(_ view: SwipeRegion, context: Context) {
        view.moved = moved
        view.completed = completed
    }
}

struct LiveSwipe: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var distance = 0.0
    let meeting: Meeting?
    let now: Date

    @ViewBuilder
    func body(content: Content) -> some View {
        if let meeting, meeting.isLive(at: now) {
            let ready = abs(distance) >= MeetingSwipe.threshold
            content
                .offset(x: reduceMotion ? 0 : min(94, max(-94, distance)))
                .opacity(ready ? 0.45 : 1)
                .overlay(alignment: distance < 0 ? .trailing : .leading) {
                    if abs(distance) > 10 {
                        Image(systemName: ready ? "checkmark.circle.fill" : "checkmark.circle")
                            .font(.title).foregroundStyle(.mint)
                            .opacity(min(1, abs(distance) / MeetingSwipe.threshold))
                    }
                }
                .clipped()
                .background(SwipeSensor(moved: { value in
                    withAnimation(value == 0 && !reduceMotion ? .easeOut(duration: 0.15) : nil) {
                        distance = value
                    }
                }, completed: { model.dismissLive(meeting) }))
                .help("Swipe left or right with two fingers to dismiss this live meeting")
                .accessibilityAction(named: "Dismiss live meeting") { model.dismissLive(meeting) }
                .id(meeting.id)
        } else {
            content
        }
    }
}
