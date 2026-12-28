import AppKit
import SwiftUI

// MARK: - Windows

/// One screen's transparent, click-through window. The small companion view moves around inside it.
@MainActor
final class OverlayStage: CompanionStage {
    let frame: CGRect
    private let panel: NSPanel
    private let canvas: NSView
    private let companion: NSHostingView<CompanionView>

    init(frame: CGRect, model: CompanionModel) {
        self.frame = frame
        canvas = NSView(frame: CGRect(origin: .zero, size: frame.size))
        canvas.wantsLayer = true
        companion = NSHostingView(rootView: CompanionView(model: model))
        companion.sizingOptions = []
        // Without this the menu bar and the notch would push the companion away from its spot.
        companion.safeAreaRegions = []
        companion.setFrameSize(CompanionMetrics.stageSize)
        panel = .clear(frame: frame, level: .companion, isClickThrough: true)
        panel.contentView = canvas
        panel.setFrame(frame, display: false)
    }

    func show() { panel.orderFrontRegardless() }

    func close() {
        companion.removeFromSuperview()
        panel.close()
    }

    func place(at center: CGPoint, opacity: Double) {
        let reach = CompanionMetrics.auraRadius
        guard frame.insetBy(dx: -reach, dy: -reach).contains(center) else {
            if companion.superview != nil { companion.removeFromSuperview() }
            return
        }
        companion.setFrameOrigin(CGPoint(
            x: center.x - frame.minX - CompanionMetrics.stageSize.width / 2,
            y: center.y - frame.minY - CompanionMetrics.stageSize.height / 2
        ))
        if companion.alphaValue != opacity { companion.alphaValue = opacity }
        if companion.superview == nil { canvas.addSubview(companion) }
    }
}

// MARK: - Frames

/// Calls back once per display refresh until the callback returns false.
@MainActor
final class FrameTicker: NSObject {
    /// Longer gaps, such as after the display slept, count as this much time so that nothing jumps.
    private static let longestFrame = 0.05

    private let onFrame: (Double) -> Bool
    private var link: CADisplayLink?
    private var previousFrame: CFTimeInterval?

    init(onFrame: @escaping (Double) -> Bool) {
        self.onFrame = onFrame
    }

    func start(on screen: NSScreen?) {
        guard link == nil, let screen else { return }
        let newLink = screen.displayLink(target: self, selector: #selector(step))
        newLink.add(to: .main, forMode: .common)
        link = newLink
    }

    func stop() {
        link?.invalidate()
        link = nil
        previousFrame = nil
    }

    @objc private func step(_ link: CADisplayLink) {
        let elapsed = previousFrame.map { link.targetTimestamp - $0 } ?? link.duration
        previousFrame = link.targetTimestamp
        if !onFrame(min(max(elapsed, 0), Self.longestFrame)) { stop() }
    }
}
