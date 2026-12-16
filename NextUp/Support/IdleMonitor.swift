import AppKit

enum IdleMonitor {
    // DimMode handles scroll events locally so inertial scrolling cannot undo a swipe.
    private static let eventTypes: [CGEventType] = [
        .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
        .leftMouseDown, .rightMouseDown, .otherMouseDown,
        .keyDown, .keyUp, .tabletPointer,
    ]

    static func secondsSinceLastInput() -> TimeInterval {
        var minimum = TimeInterval.greatestFiniteMagnitude
        for type in eventTypes {
            let interval = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: type)
            if interval >= 0 { minimum = min(minimum, interval) }
        }
        return minimum
    }
}
