import AppKit
import Combine
import SwiftUI
import WispCanvas

/// A step of a guide was done here.
struct GuideTick: Equatable, Identifiable {
    let id = UUID()
    /// The middle of the sign, on the desktop.
    let place: CGPoint
    let display: CGRect

    /// At the end of what was marked, where it hides nothing of it. At the edge of the display it stands on it.
    init(beside mark: Drawings.GuideMark) {
        let half = GuideTickView.side / 2, beside = mark.place.maxX + half + 6
        display = mark.display
        place = CGPoint(x: min(beside, mark.display.maxX - half), y: min(max(mark.place.midY, mark.display.minY + half), mark.display.maxY - half))
    }

    var frame: CGRect { CGRect(x: place.x - GuideTickView.side / 2, y: place.y - GuideTickView.side / 2, width: GuideTickView.side, height: GuideTickView.side) }
}

/// Drawn from left to right with the pen of everything else, in sage.
struct GuideTickView: View {
    static let side: CGFloat = 34

    /// Between 0 and 1. Nil draws it as it comes up.
    var progress: Double?
    @State private var isDrawn = false
    @Environment(\.accessibilityReduceMotion) private var isMotionReduced

    private static let line = [CGPoint(x: 8.4, y: 18.4), CGPoint(x: 14.4, y: 24.6), CGPoint(x: 26, y: 9.4)]
    private static let stroke = PenStroke(along: line, pen: Pen(weight: 3.6, wobble: 0.3, entry: 0.8, exit: 0.6, taper: 4, overshoot: 0, drift: 0.4, detail: 4), seed: "tick")

    var body: some View {
        ZStack {
            Path(Self.stroke.widened(by: 6).path).fill(Theme.cream)
            Path(Self.stroke.widened(by: 2.2).path).fill(Theme.plum)
            Path(Self.stroke.path).fill(Theme.sage)
        }
        .frame(width: Self.side, height: Self.side)
        .mask(alignment: .leading) { Rectangle().frame(width: Self.side * (progress ?? (isDrawn || isMotionReduced ? 1 : 0))) }
        .onAppear { withAnimation(.easeOut(duration: 0.14)) { isDrawn = true } }
        .accessibilityLabel("Done")
    }
}

/// Shows it for half a second. Clicks go through.
@MainActor
final class GuideTickWindow {
    private static let standing: Duration = .milliseconds(500)
    private static let leaving: TimeInterval = 0.16

    private var subscription: AnyCancellable?

    init(_ drawings: Drawings) {
        subscription = drawings.$tick.compactMap { $0 }.sink { [weak self] in self?.show($0) }
    }

    private func show(_ tick: GuideTick) {
        let host = NSHostingView(rootView: GuideTickView()), panel = NSPanel.clear(frame: tick.frame, level: .marks, isClickThrough: true)
        host.sizingOptions = []
        host.safeAreaRegions = []
        panel.contentView = host
        panel.setFrame(tick.frame, display: false)
        panel.orderFrontRegardless()
        Task {
            try? await Task.sleep(for: Self.standing)  // nobody cancels it
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = Self.leaving
                panel.animator().alphaValue = 0
            }, completionHandler: { MainActor.assumeIsolated { panel.close() } })
        }
    }
}
