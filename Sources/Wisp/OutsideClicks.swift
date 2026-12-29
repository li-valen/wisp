import AppKit
import WispHandsCore

/// A mouse button that went down or up in another app. Nothing is known of what was under it.
struct OutsideClick: Equatable, Sendable {
    let isDown: Bool
    /// In AppKit global coordinates.
    let place: CGPoint
    /// 2 for the second one of a double click.
    let count: Int
    let isRight: Bool
}

/// Where a guide hears clicks. Not at all, so that no test depends on what the person clicks.
struct ClickHearing {
    let follow: (@escaping (OutsideClick) -> Void) -> Any?
    var unfollow: (Any) -> Void = { _ in }
    var isButtonDown: () -> Bool = { false }
    /// Whether a window of another app than this one is on top there. In AppKit global coordinates.
    var isOfAnother: (CGPoint, pid_t) -> Bool = { _, _ in false }

    static let none = ClickHearing { _ in nil }
    @MainActor static var mac: ClickHearing {
        ClickHearing(
            follow: OutsideClicks.follow, unfollow: { NSEvent.removeMonitor($0) }, isButtonDown: { NSEvent.pressedMouseButtons != 0 },
            isOfAnother: { place, app in FrontWindow.isOfAnother(QuartzSpace.flipped(place, mainHeight: TaskCamera.mainHeight), than: app) }
        )
    }
}

/// Tells of clicks in other apps, which close whatever of Wisp's is open for a moment only. Mouse events need no permission, and nothing of them is looked
/// at but whose they are: what Wisp clicks while it carries out a task must not close the panel in the middle of a question. Only a guide that waits for a
/// click also looks at where it was.
@MainActor
enum OutsideClicks {
    static func watch(_ clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown], _ act: @escaping () -> Void) -> Any? {
        NSEvent.addGlobalMonitorForEvents(matching: clicks) { if isTheirs($0) { act() } }
    }

    /// The same with where it was, and with letting go. For as long as a guide waits, and not longer.
    static func follow(_ act: @escaping (OutsideClick) -> Void) -> Any? {
        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp]) { event in
            if isTheirs(event), let click = OutsideClick(event) { act(click) }
        }
    }

    static func isTheirs(_ event: NSEvent) -> Bool { event.cgEvent?.getIntegerValueField(.eventSourceUserData) != HandsEventTag.value }
}

extension OutsideClick {
    /// Nil for anything that is no click. An event of another app has no window here, so its place is one on the desktop.
    init?(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown, .rightMouseDown: isDown = true
        case .leftMouseUp, .rightMouseUp: isDown = false
        default: return nil
        }
        (place, count) = (event.locationInWindow, event.clickCount)
        isRight = [.rightMouseDown, .rightMouseUp].contains(event.type)
    }
}
