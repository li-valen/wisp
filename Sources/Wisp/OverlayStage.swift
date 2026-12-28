import AppKit
import SwiftUI

// MARK: - Windows

/// One screen's transparent, click-through window. The small companion view moves around inside it.
@MainActor
final class OverlayStage {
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

    /// Centers the companion on a global point, or takes it out of a window it does not reach, which also ends its
    /// animations there. While it crosses from one screen to the next, both show their part of it.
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
    private nonisolated static let longestFrame = 0.1

    private let onFrame: (Double) -> Bool
    private var link: CADisplayLink?
    private(set) var previousFrame: CFTimeInterval?

    init(onFrame: @escaping (Double) -> Bool) {
        self.onFrame = onFrame
    }

    func start(on screen: NSScreen?) {
        guard link == nil, let screen else { return }
        let newLink = screen.displayLink(target: self, selector: #selector(step))
        newLink.add(to: .main, forMode: .common)
        link = newLink
        // The ink of a mark counts from now on, too, and the first frame can be a while away.
        previousFrame = CACurrentMediaTime()
    }

    func stop() {
        link?.invalidate()
        link = nil
        previousFrame = nil
    }

    @objc private func step(_ link: CADisplayLink) {
        let elapsed = Self.time(from: previousFrame, to: link.targetTimestamp, usually: link.duration)
        previousFrame = link.targetTimestamp
        if !onFrame(elapsed) { stop() }
    }

    /// How much time a frame stands for. `previous` is the frame before, or for the first one the moment when all of it began.
    nonisolated static func time(from previous: CFTimeInterval?, to next: CFTimeInterval, usually: CFTimeInterval) -> Double {
        min(max(previous.map { next - $0 } ?? usually, 0), longestFrame)
    }
}
