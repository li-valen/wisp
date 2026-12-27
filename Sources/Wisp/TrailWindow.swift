import AppKit
import Combine
import WispCanvas
import WispCore

/// Shows a `PointerTrail`: one click-through window for each screen that has some of it.
///
/// No window exists without a trail. One that was needed stays until the keys are let go, so that it need not be made again for
/// every move. Pictures never show it, because they leave out all of Wisp's windows.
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
        changes = trail.$scene.sink { [weak self] in self?.show($0) }
    }

    private func show(_ scene: TrailScene) {
        guard scene.isHeld || !scene.isEmpty else { return clear() }
        for frame in displays() where !showing.contains(where: { $0.frame == frame }) && scene.touches(frame) {
            let stage = TrailStage(display: frame)
            let pane = open(stage, frame)
            showing.append((frame, stage, pane))
            pane.show()
        }
        showing.forEach { $0.stage.show(scene) }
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

private extension TrailScene {
    /// Room for the pen, which is wider than the line it follows.
    static let penReach: CGFloat = 8

    func touches(_ display: CGRect) -> Bool {
        let reach = display.insetBy(dx: -Self.penReach, dy: -Self.penReach)
        return tail.contains { reach.contains($0.place) } || marks.contains { $0.frame.intersects(reach) }
    }
}

/// Everything of the trail on one display, as layers. A new frame only hands the tail's three shapes over.
@MainActor
final class TrailStage: NSView {
    private let display: CGRect
    private let tail = CALayer(), ink = CALayer()
    private var marks: [PointerMark] = []
    private var sharpness: CGFloat = 2

    init(display: CGRect) {
        self.display = display
        super.init(frame: CGRect(origin: .zero, size: display.size))
        let root = CALayer()
        root.frame = bounds
        root.isGeometryFlipped = true  // the pen counts from the top left corner, like the marks
        [ink, tail].forEach(root.addSublayer)
        layer = root
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("TrailStage is only made in code") }

    func sharpen(for scale: CGFloat) { sharpness = scale }

    func show(_ scene: TrailScene) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if scene.marks != marks {
            marks = scene.marks
            fill(ink, with: marks.flatMap { drawn($0).layers })
        }
        fill(tail, with: TracedInk.tail(scene.tail.map { (local($0.place), $0.life) }).layers)
    }

    /// The seed is where the mark is, so a mark looks the same when another one is added.
    private func drawn(_ mark: PointerMark) -> TracedInk {
        let (line, seed) = (mark.line.map(local), "trace \(Int(mark.frame.minX)) \(Int(mark.frame.minY))")
        switch mark.shape {
        case .loop: return .loop(line, seed: seed)
        case .line: return .line(from: line[0], to: line[line.count - 1], seed: seed)
        }
    }

    private func local(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x - display.minX, y: display.maxY - point.y) }

    private func fill(_ group: CALayer, with shapes: [TracedInk.Layer]) {
        let known = group.sublayers?.compactMap { $0 as? CAShapeLayer } ?? []
        known.dropFirst(shapes.count).forEach { $0.removeFromSuperlayer() }
        for (index, shape) in shapes.enumerated() {
            let layer = index < known.count ? known[index] : CAShapeLayer()
            (layer.path, layer.fillColor, layer.contentsScale) = (shape.path, shape.color, sharpness)
            if layer.superlayer == nil { group.addSublayer(layer) }
        }
    }
}
