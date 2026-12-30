import AppKit
import Combine
import SwiftUI

/// Hangs the slip under the menu bar, where it hides the least. It never takes the keyboard, and only its cross takes a click: every other one goes to what lies
/// under it. While the pointer is there it is nearly gone, so that nobody has to guess what that is. The slip of a task comes first, and this one makes way.
@MainActor
final class ListeningWindow {
    private enum Timing { static let arrival: TimeInterval = 0.12, leaving: TimeInterval = 0.12 }
    private static let faint: CGFloat = 0.25

    private let board: ListeningBoard, drawings: Drawings
    private let place: WindowPlace
    private(set) var paper: NSPanel?, cross: NSPanel?
    /// How much of it can be seen now.
    private var aim: CGFloat = 1
    private var subscriptions: Set<AnyCancellable> = []
    /// Brings one of its windows up. A test opens none.
    private let bringUp: @MainActor (NSPanel) -> Void

    init(_ board: ListeningBoard, in drawings: Drawings, bringUp: @escaping @MainActor (NSPanel) -> Void = { @MainActor panel in panel.orderFrontRegardless() }) {
        (self.board, self.drawings, self.bringUp) = (board, drawings, bringUp)
        place = WindowPlace(.listening, in: drawings)
        // @Published announces a value before storing it, so only the value passed in is current.
        board.$news.map { $0 != nil }.removeDuplicates().sink { [weak self] in $0 ? self?.hang() : self?.takeDown() }.store(in: &subscriptions)
        drawings.$ownWindows.map { $0[.work] }.removeDuplicates().sink { [weak self] in self?.makeWay(for: $0) }.store(in: &subscriptions)
        drawings.workSlips.$panel.removeDuplicates().sink { [weak self] in self?.makeWay(for: $0) }.store(in: &subscriptions)
        drawings.$isLending.removeDuplicates().sink { [weak self] in self?.cross?.ignoresMouseEvents = $0 }.store(in: &subscriptions)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification).sink { [weak self] _ in self?.move(clearOf: nil) }.store(in: &subscriptions)
    }

    // MARK: - Coming and going

    private func hang() {
        guard paper == nil, let frame = frame(near: drawings.pointer(), clearOf: nil) else { return }
        let paper = NSPanel.clear(frame: frame, level: .slip, isClickThrough: true), cross = NSPanel.clear(frame: Self.cross(of: frame), level: .slip, isClickThrough: drawings.isLending)
        paper.title = "Wisp listens"
        cross.title = "Stop listening"
        paper.contentView = Self.host(ListeningSlip(board: board), frame.size)
        cross.contentView = Self.host(ListeningCross { [weak board] in board?.onEnd() }, cross.frame.size)
        (self.paper, self.cross, aim) = (paper, cross, 1)
        for (panel, frame) in [(paper, frame), (cross, Self.cross(of: frame))] {
            panel.setFrame(frame, display: false)
            panel.alphaValue = 0
            bringUp(panel)
            fade(panel, to: 1, in: Timing.arrival)
        }
        place.opened(paper)
    }

    private static func host(_ view: some View, _ size: CGSize) -> NSView {
        let host = FirstClickView(rootView: AnyView(view))
        host.sizingOptions = []
        host.safeAreaRegions = []
        host.frame = CGRect(origin: .zero, size: size)
        return host
    }

    private func takeDown() {
        place.closed()
        let panels = [paper, cross].compactMap { $0 }
        (paper, cross) = (nil, nil)
        panels.forEach { panel in
            panel.ignoresMouseEvents = true
            fade(panel, to: 0, in: Timing.leaving)
        }
        Task {  // nothing ends this, or the windows would stay
            try? await Task.sleep(for: .seconds(Timing.leaving))
            panels.forEach { $0.close() }
        }
    }

    private func fade(_ panel: NSPanel, to opacity: CGFloat, in time: TimeInterval) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = time
            panel.animator().alphaValue = opacity
        }
    }

    // MARK: - Where

    private static func cross(of frame: CGRect) -> CGRect {
        CGRect(x: frame.maxX - ListeningSlip.crossSide - 4, y: frame.minY, width: ListeningSlip.crossSide, height: frame.height)
    }

    private func frame(near pointer: CGPoint, clearOf other: CGRect?) -> CGRect? {
        let shown = drawings.boards.map(\.frame) + drawings.windowFrames(but: .listening) + drawings.allMarked.flatMap(\.markedAreas) + [other].compactMap { $0 }
        return WorkSlipPlace(displays: drawings.displays(), pointer: pointer, shown: shown, controls: drawings.workSlips.controls ?? drawings.keeper.fit().controls, size: ListeningSlip.size).frame
    }

    private func makeWay(for other: CGRect?) {
        if let paper, let other, other.intersects(paper.frame) { move(clearOf: other) }
    }

    private func move(clearOf other: CGRect?) {
        guard let paper, let cross, let frame = frame(near: CGPoint(x: paper.frame.midX, y: paper.frame.midY - ListeningSlip.size.height * 3), clearOf: other) else { return }
        paper.setFrame(frame, display: true)
        cross.setFrame(Self.cross(of: frame), display: true)
    }

    /// Call it now and then with the place of the pointer.
    func pointerMoved(to pointer: CGPoint) {
        guard let paper, let cross else { return }
        let opacity = paper.frame.contains(pointer) && !cross.frame.contains(pointer) ? Self.faint : 1
        guard opacity != aim else { return }
        fade(paper, to: opacity, in: Timing.arrival)
        aim = opacity
    }
}

/// The first click counts, although another app is in front.
private final class FirstClickView: NSHostingView<AnyView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
