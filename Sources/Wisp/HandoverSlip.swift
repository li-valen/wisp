import AppKit
import Combine
import SwiftUI
import WispCanvas
import WispCore

/// A small slip of paper that offers to do what was just shown. The same paper, ink and lamp as the labels, but torn off at the
/// bottom and with a coral stroke under the words: a label is there to be read, this one to be pressed.
struct HandoverSlip: View {
    /// Its window has exactly this size, with room for the rim and the shadow.
    static let size = CGSize(width: 137, height: 40)

    var isHovered = false
    var isPressed = false

    private static let ember = EmberDrawing(size: CGSize(width: 11, height: 14.5), weight: 1.3)
    static let paper = TornPaper(size: size, seed: "handover")

    /// The pointer and a press only change the color of the paper. Nothing of it moves, grows or changes its shape.
    var body: some View {
        ZStack {
            paper
            words
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }

    private var paper: some View {
        ZStack {
            TornPaperView(paper: Self.paper)
            if isHovered || isPressed { Self.paper.sheet.fill(Theme.apricot).opacity(isPressed ? 1 : 0.55) }
            Self.paper.line.fill(Theme.plum)
        }
    }

    private var words: some View {
        HStack(spacing: 7) {
            EmberArt(drawing: Self.ember)
            Text(verbatim: HandoverWords.onTheSlip)
                .font(Theme.labelFont)
                .foregroundStyle(Theme.plum)
                .fixedSize()
                .overlay(alignment: .bottom) { InkSwash().fill(Theme.coral).frame(height: 4).offset(y: 3) }
        }
        .offset(y: -2.5)
    }
}

// MARK: - Its window

extension NSWindow.Level {
    /// Just below open menus, so that it never covers one. That is also below the marks and the companion, which let clicks through.
    static let slip = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1)
}

/// Shows the slip in a window of its own for as long as `Handover` has one. The keyboard stays with the app in front.
@MainActor
final class SlipWindow {
    /// With any button: a menu can open anywhere near, and with the right one it always does.
    static let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
    private static let arrival: TimeInterval = 0.18
    /// Nobody clicks something on purpose that has only just come. Until then a click goes to what is under the slip.
    private static let calm: TimeInterval = 0.4

    private let handover: Handover
    private var panel: NSPanel?
    private var monitor: Any?
    private var changes: AnyCancellable?

    init(_ handover: Handover) {
        self.handover = handover
        // @Published announces a value before storing it, so only the value passed in is current.
        changes = handover.$offer.sink { [weak self] in self?.show($0) }
    }

    private func show(_ offer: Handover.Offer) {
        watchClicks(isOn: offer != .none)
        panel?.close()
        panel = nil
        guard case let .there(frame) = offer else { return }
        let panel = Self.panel(at: frame, calm: Self.calm) { [weak handover] in handover?.accept() }
        self.panel = panel
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.arrival
            panel.animator().alphaValue = 1
        }
    }

    /// Mouse events need no permission. Only clicks in other apps arrive here, and nothing of them is looked at.
    private func watchClicks(isOn: Bool) {
        if isOn, monitor == nil {
            monitor = OutsideClicks.watch(Self.clicks) { [weak handover] in handover?.clickedElsewhere() }
        } else if !isOn, let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    static func panel(at frame: CGRect, calm: TimeInterval, onClick: @escaping () -> Void) -> NSPanel {
        let panel = NSPanel.clear(frame: frame, level: .slip, isClickThrough: true)
        panel.title = HandoverWords.onTheSlip
        panel.contentView = SlipStage(onClick: onClick)
        panel.setFrame(frame, display: false)
        DispatchQueue.main.asyncAfter(deadline: .now() + calm) { [weak panel] in panel?.ignoresMouseEvents = false }
        return panel
    }
}

/// Takes the clicks. The first one counts, although another app is in front.
@MainActor
final class SlipStage: NSView {
    private let host = NSHostingView(rootView: HandoverSlip())
    private let onClick: () -> Void
    private var isHovered = false { didSet { redraw() } }
    private var isPressed = false { didSet { redraw() } }

    init(onClick: @escaping () -> Void) {
        self.onClick = onClick
        super.init(frame: .zero)
        host.sizingOptions = []
        host.safeAreaRegions = []
        host.autoresizingMask = [.width, .height]
        addSubview(host)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(HandoverWords.onTheSlip)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("SlipStage is only made in code") }

    override func hitTest(_ point: NSPoint) -> NSView? { bounds.contains(convert(point, from: superview)) ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    override func mouseDown(with event: NSEvent) { isPressed = true }
    override func mouseDragged(with event: NSEvent) { isPressed = isOver(event) }

    override func mouseUp(with event: NSEvent) {
        isPressed = false
        if isOver(event) { click() }
    }

    override func accessibilityPerformPress() -> Bool {
        click()
        return true
    }

    private func isOver(_ event: NSEvent) -> Bool { bounds.contains(convert(event.locationInWindow, from: nil)) }

    /// A click closes this window, so AppKit gets to finish with the event first.
    private func click() {
        let onClick = onClick
        DispatchQueue.main.async { onClick() }
    }

    private func redraw() { host.rootView = HandoverSlip(isHovered: isHovered, isPressed: isPressed) }
}
