import ApplicationServices
import os
import WispHandsCore

/// Notices when the person takes their mouse back while a reflex runs: a press, or a move of more than a nudge, in the window that it works in. It only listens, on
/// a thread of its own, and does not take Wisp's own clicks for theirs.
public final class ReflexTap: Sendable {
    private let close: @Sendable () -> Void

    /// Nil without the permission: whoever cannot be heard must not be worked beside.
    /// - Parameter onMove: Called once, on that thread.
    public init?(in area: CGRect, onMove: @escaping @Sendable () -> Void) {
        let rule = OSAllocatedUnfairLock(initialState: MouseRule(area: area))
        let types: [CGEventType] = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        guard AXIsProcessTrusted() else { return nil }
        let opened = KeyHold.Mac.open({ type, event in
            let isTheirs = event.getIntegerValueField(.eventSourceUserData) != HandsEventTag.value
            guard isTheirs else { return false }
            let step = abs(event.getDoubleValueField(.mouseEventDeltaX)) + abs(event.getDoubleValueField(.mouseEventDeltaY))
            let isPress = [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(type), place = event.location
            if rule.withLock({ $0.isTaken(at: place, by: step, isPress: isPress, now: ProcessInfo.processInfo.systemUptime) }) { onMove() }
            return false
        }, with: { _, callback, info in
            CGEvent.tapCreate(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
                eventsOfInterest: types.reduce(0) { $0 | 1 << $1.rawValue }, callback: callback, userInfo: info
            )
        })
        guard let opened else { return nil }
        close = opened
    }

    public func stop() { close() }
}

/// When a mouse is theirs again. A table that was knocked against is no hand.
struct MouseRule {
    private static let nudge = 4.0, window = 0.2

    let area: CGRect
    private var moves: [(at: Double, by: Double)] = []
    private var isOver = false

    init(area: CGRect) { self.area = area }

    /// Says yes once.
    mutating func isTaken(at place: CGPoint, by step: Double, isPress: Bool, now: Double) -> Bool {
        guard !isOver, area.contains(place) else { return false }
        moves = moves.filter { now - $0.at < Self.window } + [(now, step)]
        isOver = isPress || moves.reduce(0) { $0 + $1.by } >= Self.nudge
        return isOver
    }
}
