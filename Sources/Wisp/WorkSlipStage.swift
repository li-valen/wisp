import AppKit
import SwiftUI

/// Takes the clicks of the slip. The first one counts, although another app is in front, and also if a new line has come while the button was down. The paper
/// beside the buttons is to drag it by.
@MainActor
final class WorkSlipStage: NSView {
    var slip: WorkSlip {
        didSet {
            if oldValue.buttons != slip.buttons { changedAt = .now }
            redraw()
        }
    }
    var onHover: (Bool) -> Void = { _ in }
    /// With the place of its lower left corner on the desktop.
    var onDrag: (CGPoint) -> Void = { _ in }
    /// It is only fading.
    var isOver = false
    /// On the desktop. The place in an event is measured in the window, which moves.
    var pointer: () -> CGPoint = { NSEvent.mouseLocation }

    private let host: NSHostingView<WorkSlipView>
    /// When its buttons became others. Where "Next" was there may be "Stop" now, so for a moment they do nothing.
    private var changedAt: ContinuousClock.Instant?
    private static let calm: Duration = .milliseconds(400)
    private var hovered: Int? { didSet { if hovered != oldValue { redraw() } } }
    /// Where the button of the mouse went down. Nil once the paper is dragged.
    private var pressed: (name: String?, at: CGPoint)?
    /// From the corner of the window to the pointer, while the paper is held.
    private var grip: CGVector?
    /// A hand is never quite still during a click.
    private static let clickRoom: CGFloat = 3

    init(_ slip: WorkSlip) {
        self.slip = slip
        host = NSHostingView(rootView: WorkSlipView(slip: slip))
        super.init(frame: CGRect(origin: .zero, size: WorkSlipView.size))
        host.sizingOptions = []
        host.safeAreaRegions = []
        host.frame = bounds
        host.autoresizingMask = [.width, .height]
        addSubview(host)
        watchPointer(isInside: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("WorkSlipStage is only made in code") }

    private func redraw() { host.rootView = WorkSlipView(slip: slip, hovered: hovered) }

    // MARK: - The pointer

    /// - Parameter isInside: Whether it is there already, so that it is noticed when it leaves.
    func watchPointer(isInside: Bool) {
        trackingAreas.forEach(removeTrackingArea)
        let options: NSTrackingArea.Options = [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect]
        addTrackingArea(NSTrackingArea(rect: .zero, options: isInside ? options.union(.assumeInside) : options, owner: self))
        if !isInside { hovered = nil }
        onHover(isInside)
    }

    override func mouseEntered(with event: NSEvent) { onHover(true) }
    override func mouseMoved(with event: NSEvent) { hovered = button(at: event) }
    override func mouseExited(with event: NSEvent) {
        hovered = nil
        onHover(false)
    }

    // MARK: - Clicks

    override func hitTest(_ point: NSPoint) -> NSView? { bounds.contains(convert(point, from: superview)) ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        let index = button(at: event), pointer = pointer()
        pressed = (index.map { slip.buttons[$0].name }, pointer)
        hovered = index
        guard index == nil, let corner = window?.frame.origin else { return }
        grip = CGVector(dx: pointer.x - corner.x, dy: pointer.y - corner.y)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let grip else { return hovered = button(at: event) }
        let pointer = pointer()
        if let start = pressed?.at, hypot(pointer.x - start.x, pointer.y - start.y) < Self.clickRoom { return }
        pressed = nil
        onDrag(CGPoint(x: pointer.x - grip.dx, y: pointer.y - grip.dy))
    }

    override func mouseUp(with event: NSEvent) {
        defer { (pressed, grip) = (nil, nil) }
        guard let pressed, !isOver, isCalm else { return }
        let act: (@MainActor () -> Void)?
        if let name = pressed.name {
            act = button(at: event).flatMap { slip.buttons[$0].name == name ? slip.buttons[$0].press : nil }
        } else {
            act = slip.buttons.isEmpty ? slip.onClick : nil
        }
        // It may close this window, so AppKit gets to finish with the event first.
        if let act { DispatchQueue.main.async { act() } }
    }

    private var isCalm: Bool { changedAt.map { $0.duration(to: .now) >= Self.calm } ?? true }

    private func button(at event: NSEvent) -> Int? {
        WorkSlipView.button(at: convert(event.locationInWindow, from: nil), of: slip.buttons)
    }
}
