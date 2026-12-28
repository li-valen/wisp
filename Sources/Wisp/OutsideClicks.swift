import AppKit
import WispHandsCore

/// Tells of clicks in other apps, which close whatever of Wisp's is open for a moment only. Mouse events need no permission, and nothing of them is looked
/// at but whose they are: what Wisp clicks while it carries out a task must not close the panel in the middle of a question.
@MainActor
enum OutsideClicks {
    static func watch(_ clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown], _ act: @escaping () -> Void) -> Any? {
        NSEvent.addGlobalMonitorForEvents(matching: clicks) { if isTheirs($0) { act() } }
    }

    static func isTheirs(_ event: NSEvent) -> Bool { event.cgEvent?.getIntegerValueField(.eventSourceUserData) != HandsEventTag.value }
}
