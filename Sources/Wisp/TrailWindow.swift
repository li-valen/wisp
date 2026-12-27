import AppKit
import Combine
import WispCore

/// Shows the marks of a `PointerTrail`: one click-through window for each screen that has some of them.
///
/// No window exists without a mark. Pictures never show it, because they leave out all of Wisp's windows.
@MainActor
final class TrailWindow {
    /// What a stage is shown in. Tests count stand-ins, so that no window opens.
    struct Pane {
        let show: () -> Void
        /// Lets it fade, and calls back when it is gone.
        let fade: (@escaping @MainActor () -> Void) -> Void
        let close: () -> Void
    }

    private let displays: () -> [CGRect]
    private let open: @MainActor (TrailStage, CGRect) -> Pane
    private var showing: [(frame: CGRect, stage: TrailStage, pane: Pane)] = []
    /// Windows on their way out. They keep what was on them.
    private var leaving = 0
    private var changes: AnyCancellable?

    /// How many windows there are.
    var count: Int { showing.count + leaving }

    init(
        _ trail: PointerTrail, displays: @escaping () -> [CGRect] = { NSScreen.screens.map(\.frame) },
        open: @escaping @MainActor (TrailStage, CGRect) -> Pane = TrailWindow.panel
    ) {
        self.displays = displays
        self.open = open
        // @Published announces a value before storing it, so only the value passed in is current.
        changes = trail.$marks.sink { [weak self] in self?.show($0) }
    }

    private func show(_ marks: [PointerMark]) {
        guard !marks.isEmpty else { return clear() }
        for frame in displays() where !showing.contains(where: { $0.frame == frame }) && marks.touch(frame) {
            let stage = TrailStage(display: frame)
            let pane = open(stage, frame)
            showing.append((frame, stage, pane))
            pane.show()
        }
        showing.forEach { $0.stage.show(marks) }
    }

    private func clear() {
        let gone = showing.map(\.pane)
        showing = []
        leaving += gone.count
        for pane in gone {
            pane.fade { [weak self] in
                pane.close()
                self?.leaving -= 1
            }
        }
    }

    // MARK: - The real window

    private static let fading = 0.25

    static func panel(for stage: TrailStage, on frame: CGRect) -> Pane {
        let panel = NSPanel.clear(frame: frame, level: .marks, isClickThrough: true)
        panel.contentView = stage
        panel.setFrame(frame, display: false)
        stage.sharpen(for: panel.backingScaleFactor)
        return Pane(
            show: { panel.orderFrontRegardless() },
            fade: { done in
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = fading
                    panel.animator().alphaValue = 0
                } completionHandler: { MainActor.assumeIsolated(done) }
            },
            close: { panel.close() }
        )
    }
}

private extension [PointerMark] {
    func touch(_ display: CGRect) -> Bool {
        let penReach: CGFloat = 8  // the pen is wider than the line it follows
        return contains { $0.frame.intersects(display.insetBy(dx: -penReach, dy: -penReach)) }
    }
}

/// The marks on one display, as layers.
@MainActor
final class TrailStage: NSView {
    private let display: CGRect
    private let ink = CALayer()
    private var marks: [PointerMark] = []
    private var sharpness: CGFloat = 2

    init(display: CGRect) {
        self.display = display
        super.init(frame: CGRect(origin: .zero, size: display.size))
        let root = CALayer()
        root.frame = bounds
        root.addSublayer(ink)
        layer = root
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("TrailStage is only made in code") }

    func sharpen(for scale: CGFloat) { sharpness = scale }

    func show(_ next: [PointerMark]) {
        guard next != marks else { return }
        marks = next
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fill(ink, with: marks.flatMap { TraceInk.mark($0, at: local) })
        CATransaction.commit()
    }

    /// The pen counts from the top left corner, like the marks, and layers from the bottom left one.
    private func upright(_ path: CGPath) -> CGPath {
        var flip = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: display.height)
        return path.copy(using: &flip) ?? path
    }

    private func local(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x - display.minX, y: display.maxY - point.y) }

    private func fill(_ group: CALayer, with shapes: [TraceInk.Shape]) {
        let known = group.sublayers?.compactMap { $0 as? CAShapeLayer } ?? []
        known.dropFirst(shapes.count).forEach { $0.removeFromSuperlayer() }
        for (index, shape) in shapes.enumerated() {
            let layer = index < known.count ? known[index] : CAShapeLayer()
            (layer.path, layer.fillColor, layer.contentsScale) = (upright(shape.path), shape.color, sharpness)
            if layer.superlayer == nil { group.addSublayer(layer) }
        }
    }
}
