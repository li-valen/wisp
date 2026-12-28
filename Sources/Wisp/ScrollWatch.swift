import AppKit
import os

/// Notices that something was scrolled in another app, while it is on. macOS hands over scrolling and nothing else, and asks for no
/// permission for that.
@MainActor
final class ScrollWatch {
    /// Called with the place of the pointer, once something has moved by enough to matter.
    var onScroll: ((CGPoint) -> Void)?

    private static let log = Logger(subsystem: "com.valen.wisp", category: "scroll")
    /// In points. Fingers that only rest on a trackpad scroll by one or two.
    private static let leastDistance: CGFloat = 8
    /// What one line of a mouse wheel is worth.
    private static let line: CGFloat = 10

    private var monitor: Any?
    private var offset = CGVector.zero

    deinit { if let monitor { NSEvent.removeMonitor(monitor) } }

    func set(isOn: Bool) {
        guard isOn != (monitor != nil) else { return }
        if isOn {
            offset = .zero
            monitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] in self?.saw($0) }
            if monitor == nil { Self.log.error("Scrolling cannot be watched") }  // the marks then go after a few minutes
        } else {
            monitor.map(NSEvent.removeMonitor)
            monitor = nil
        }
    }

    /// A wheel that Wisp turns can be meant for a window behind this one, and whoever turns it takes away the marks that go with it.
    func saw(_ event: NSEvent) {
        guard OutsideClicks.isTheirs(event) else { return }
        let step = event.hasPreciseScrollingDeltas ? 1 : Self.line
        moved(by: CGVector(dx: event.scrollingDeltaX * step, dy: event.scrollingDeltaY * step), at: NSEvent.mouseLocation)
    }

    func moved(by distance: CGVector, at place: CGPoint) {
        offset = CGVector(dx: offset.dx + distance.dx, dy: offset.dy + distance.dy)
        guard max(abs(offset.dx), abs(offset.dy)) >= Self.leastDistance else { return }
        offset = .zero
        onScroll?(place)
    }
}
