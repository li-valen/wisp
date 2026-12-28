import AppKit
import SwiftUI

/// Where a play is seen: three layers over the still picture, paper included, so whatever lies below may change meanwhile. It is empty
/// and costs nothing while nothing plays.
@MainActor
final class MovingScreen: NSView, PlayerScreen {
    private let paper = CALayer(), traces = CALayer(), ink = CALayer()
    /// Called when it has come into a window, or onto a display with other pixels.
    var onChange: (() -> Void)?

    init() {
        super.init(frame: .zero)
        let root = CALayer()
        // Its own tree, which AppKit leaves alone. All layers are as large as the sheet, so it does not matter which way up it is.
        layer = root
        wantsLayer = true
        for part in [paper, traces, ink] {
            part.isHidden = true
            part.contentsGravity = .resize
            root.addSublayer(part)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("MovingScreen is only made in code") }

    var isSeen: Bool { window != nil }
    /// Pixels for a point where it is seen.
    var displayScale: CGFloat { window?.backingScaleFactor ?? 2 }

    /// Clicks are for the card.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        unanimated { [paper, traces, ink].forEach { $0.frame = bounds } }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { onChange?() }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        onChange?()
    }

    func show(_ plates: Plates) {
        unanimated {
            paper.contents = plates.paper.surface
            traces.contents = plates.traces?.surface
        }
    }

    func show(_ print: Print) {
        unanimated {
            ink.contents = print.ink.surface
            traces.opacity = Float(print.traceStrength)
            guard ink.isHidden else { return }
            [paper, traces, ink].forEach { $0.isHidden = false }
        }
    }

    /// The still picture is seen again.
    func clear() {
        unanimated {
            for part in [paper, traces, ink] { (part.isHidden, part.contents) = (true, nil) }
        }
    }

    private func unanimated(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }
}

struct MovingScreenView: NSViewRepresentable {
    let player: StagePlayer

    func makeNSView(context _: Context) -> MovingScreen {
        let screen = MovingScreen()
        hand(screen)
        return screen
    }

    /// The card may show another board now.
    func updateNSView(_ screen: MovingScreen, context _: Context) { hand(screen) }

    private func hand(_ screen: MovingScreen) {
        guard player.projection.screen !== screen else { return }
        screen.onChange = { [weak player] in player?.screenChanged() }
        player.attach(screen)
    }

    static func dismantleNSView(_ screen: MovingScreen, coordinator _: ()) {
        screen.onChange = nil
        screen.clear()
    }
}
