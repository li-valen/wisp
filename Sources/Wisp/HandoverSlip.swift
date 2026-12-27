import AppKit
import Combine
import SwiftUI
import WispCanvas
import WispCore

/// A small slip of paper that offers to do what was just shown.
struct HandoverSlip: View {
    /// Its window has exactly this size, so that nothing around it takes a click.
    static let size = CGSize(width: 126, height: 34)

    var isHovered = false
    var isPressed = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let theme = CanvasTheme.resolved(for: colorScheme)
        HStack(spacing: 7) {
            EmberShape().fill(theme.accent.color)
                .overlay(EmberShape().stroke(theme.ink.color, lineWidth: 1))
                .frame(width: 10, height: 13.5)
            Text(verbatim: HandoverWords.onTheSlip)
                .font(Theme.labelFont)
                .foregroundStyle(theme.ink.color)
                .fixedSize()
                .overlay(alignment: .bottom) {
                    PenLine().fill(theme.accent.color).frame(height: 3.5).offset(y: 3).opacity(isHovered ? 1 : 0.55)
                }
        }
        .offset(y: -1.5)
        .frame(width: Self.size.width, height: Self.size.height)
        .background { paper(theme) }
        .opacity(isPressed ? 0.8 : 1)
    }

    private func paper(_ theme: CanvasTheme) -> some View {
        let sheet = TornPaper()
        let colors = isHovered ? [theme.card.color, theme.paper.color] : [theme.paper.color, theme.paperShade.color]
        return sheet
            .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(sheet.stroke(theme.paperEdge.color, lineWidth: 1))
            .padding(0.5)
    }
}

/// Round at the top, and torn off by hand at the bottom. The same tear every time.
private struct TornPaper: Shape {
    /// How far the tear is above the lower edge, in points, from the right to the left.
    private static let tear: [CGFloat] = [0.6, 2.4, 1.1, 2.9, 1.6, 0.2, 1.9, 0.9, 2.7, 1.3, 2.2, 0.4, 1.7, 0.8]
    private static let radius: CGFloat = 8

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY - 1))
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.minY), radius: Self.radius)
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.maxY), radius: Self.radius)
        let step = rect.width / CGFloat(Self.tear.count - 1)
        for (index, height) in Self.tear.enumerated() {
            path.addLine(to: CGPoint(x: rect.maxX - CGFloat(index) * step, y: rect.maxY - height))
        }
        path.closeSubpath()
        return path
    }
}

/// One stroke of a pen: it lands thick, sags a little and lifts off thin.
private struct PenLine: Shape {
    func path(in rect: CGRect) -> Path {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height) }
        var path = Path()
        path.move(to: at(0, 0.55))
        path.addCurve(to: at(1, 0.1), control1: at(0.3, 0.05), control2: at(0.7, 0.55))
        path.addCurve(to: at(0.01, 1), control1: at(0.72, 0.95), control2: at(0.3, 0.6))
        path.addQuadCurve(to: at(0, 0.55), control: at(-0.015, 0.8))
        path.closeSubpath()
        return path
    }
}

// MARK: - Its window

extension NSWindow.Level {
    /// Just above the marks.
    static let slip = NSWindow.Level(rawValue: NSWindow.Level.marks.rawValue + 1)
}

/// Shows the slip in a window of its own for as long as `Handover` has one. The keyboard stays with the app in front.
@MainActor
final class SlipWindow {
    private static let arrival: TimeInterval = 0.18

    private let handover: Handover
    private var panel: NSPanel?
    private var clicks: Any?
    private var changes: AnyCancellable?

    init(_ handover: Handover) {
        self.handover = handover
        // @Published announces a value before storing it, so only the value passed in is current.
        changes = handover.$slip.sink { [weak self] in self?.show($0) }
    }

    private func show(_ frame: CGRect?) {
        if let clicks { NSEvent.removeMonitor(clicks) }
        panel?.close()
        (panel, clicks) = (nil, nil)
        guard let frame else { return }
        let panel = Self.panel(at: frame) { [weak handover] in handover?.accept() }
        self.panel = panel
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.arrival
            panel.animator().alphaValue = 1
        }
        // Mouse events need no permission, and only where the click was matters.
        clicks = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak handover] _ in
            handover?.clicked(at: NSEvent.mouseLocation)
        }
    }

    static func panel(at frame: CGRect, onClick: @escaping () -> Void) -> NSPanel {
        let panel = NSPanel.clear(frame: frame, level: .slip, isClickThrough: false)
        panel.title = HandoverWords.onTheSlip
        panel.hasShadow = true
        panel.contentView = SlipStage(onClick: onClick)
        panel.setFrame(frame, display: false)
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
