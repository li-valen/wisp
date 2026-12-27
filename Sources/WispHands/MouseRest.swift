import CoreGraphics
import WispHandsCore

extension StopWatcher {
    /// Asking for that needs no permission, and says nothing about where the mouse is.
    public var stillness: @Sendable () -> Duration {
        { .seconds(CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .mouseMoved)) }
    }
}
