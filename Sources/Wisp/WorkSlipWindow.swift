import AppKit
import Combine
import SwiftUI

/// Hangs the slip where `WorkSlipPlace` says. There it stays until it is gone, whatever it says meanwhile, unless somebody drags it. The keyboard stays with
/// the app in front.
@MainActor
final class WorkSlipWindow {
    private enum Timing {
        static let arrival: TimeInterval = 0.18, leaving: TimeInterval = 0.12
        /// Nobody clicks something on purpose that has only just come. Until then a click goes to what is under it.
        static let calm: Duration = .milliseconds(400)
        /// A click on Stop that comes a moment too late hits paper that is just fading, and nothing in the app behind it.
        static let lateClick: Duration = .milliseconds(300)
        /// The pointer may only pass on its way to the menu bar.
        static let passing: Duration = .milliseconds(250)
    }

    /// Around the slip, for what is dragged close by.
    private static let aimRoom: CGFloat = 12

    private let drawings: Drawings
    private let place: WindowPlace
    private(set) var panel: NSPanel?
    private var stage: WorkSlipStage?
    private(set) var list: NSPanel?
    /// It is new, so clicks go through.
    private var isNew = true { didSet { letThrough() } }
    /// Wisp's panel has come to where it hangs.
    private var isAway = false
    private var calming: Task<Void, Never>?, listing: Task<Void, Never>?
    private var subscriptions: Set<AnyCancellable> = []
    private var slips: WorkSlips { drawings.workSlips }

    /// Brings one of its windows up. A test opens none.
    private let bringUp: @MainActor (NSPanel) -> Void

    init(_ drawings: Drawings, bringUp: @escaping @MainActor (NSPanel) -> Void = { @MainActor panel in panel.orderFrontRegardless() }) {
        (self.drawings, self.bringUp) = (drawings, bringUp)
        place = WindowPlace(.work, in: drawings)
        // @Published announces a value before storing it, so only the value passed in is current.
        drawings.workSlips.$shown.sink { [weak self] in self?.show($0) }.store(in: &subscriptions)
        drawings.workSlips.$panel.removeDuplicates().sink { [weak self] in self?.makeWay(for: $0) }.store(in: &subscriptions)
        drawings.$isLending.removeDuplicates().sink { [weak self] in self?.letThrough(isLending: $0) }.store(in: &subscriptions)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.hangAnew() }.store(in: &subscriptions)
    }

    // MARK: - Coming and going

    private func show(_ slip: WorkSlip?) {
        guard let slip else { return takeDown() }
        if let stage { stage.slip = slip } else { hang(slip) }
        if let list, !slip.steps.isEmpty { fill(list, with: slip.steps) }
    }

    private func frame(near pointer: CGPoint) -> CGRect? {
        WorkSlipPlace(
            displays: drawings.displays(), pointer: pointer,
            shown: drawings.boards.map(\.frame) + drawings.windowFrames(but: .listening) + drawings.allMarked.flatMap(\.markedAreas),
            controls: slips.controls ?? drawings.keeper.fit().controls, moved: slips.moved
        ).frame
    }

    private func hang(_ slip: WorkSlip) {
        guard let frame = frame(near: drawings.pointer()) else { return }
        let panel = NSPanel.clear(frame: frame, level: .slip, isClickThrough: true), stage = WorkSlipStage(slip)
        panel.title = "Wisp at work"
        stage.onHover = { [weak self] in self?.pointerMoved(isInside: $0) }
        stage.onDrag = { [weak self] in self?.drag(to: $0) }
        panel.contentView = stage
        panel.setFrame(frame, display: false)
        (self.panel, self.stage, isAway, isNew) = (panel, stage, false, true)
        show(panel, for: Timing.arrival)
        place.opened(panel)
        makeWay(for: slips.panel)
        calming = Task { [weak self] in
            // Sleeping only fails when the slip has gone.
            do { try await Task.sleep(for: Timing.calm) } catch { return }
            if !Task.isCancelled { self?.isNew = false }
        }
    }

    private func show(_ panel: NSPanel, for time: TimeInterval) {
        panel.alphaValue = 0
        bringUp(panel)
        fade(panel, to: 1, in: time)
    }

    private func fade(_ panel: NSPanel, to opacity: CGFloat, in time: TimeInterval) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = time
            panel.animator().alphaValue = opacity
        }
    }

    private func takeDown() {
        calming?.cancel()
        closeList()
        slips.isPointedAt = false
        place.closed()
        guard let panel else { return }
        stage?.isOver = true
        (self.panel, stage) = (nil, nil)
        fade(panel, to: 0, in: Timing.leaving)
        Task {  // nothing ends this, or the window would stay
            do { try await Task.sleep(for: Timing.lateClick) } catch { return panel.close() }
            panel.close()
        }
    }

    // MARK: - Who gets the clicks

    /// While a step uses the real mouse right here, it gets no click. Anywhere else it does, or there would be no Stop while Wisp types a long text.
    /// - Parameter isLending: What is about to be stored.
    private func letThrough(isLending: Bool? = nil) {
        guard let panel, let stage else { return }
        let isAimedAt = (isLending ?? drawings.isLending) && Self.isInTheWay(panel.frame, of: slips.aims)
        let letsThrough = isNew || isAimedAt || isAway
        guard panel.ignoresMouseEvents != letsThrough else { return }
        panel.ignoresMouseEvents = letsThrough
        // The pointer comes and goes without a word meanwhile.
        stage.watchPointer(isInside: !letsThrough && panel.frame.contains(drawings.pointer()))
    }

    /// Also for something that is dragged across it.
    static func isInTheWay(_ frame: CGRect, of aims: [CGPoint]) -> Bool {
        let area = frame.insetBy(dx: -aimRoom, dy: -aimRoom)
        guard let first = aims.first, let last = aims.last else { return false }
        let steps = max(1, Int(hypot(last.x - first.x, last.y - first.y) / aimRoom))
        return (0...steps).contains { step in
            let part = CGFloat(step) / CGFloat(steps)
            return area.contains(CGPoint(x: first.x + (last.x - first.x) * part, y: first.y + (last.y - first.y) * part))
        }
    }

    private static func isUnder(_ panel: CGRect?, _ frame: CGRect) -> Bool { panel?.intersects(frame) ?? false }

    /// The panel has the same words and a Stop at its top.
    private func makeWay(for area: CGRect?) {
        guard let panel else { return }
        let isAway = Self.isUnder(area, panel.frame)
        if isAway != self.isAway { fade(panel, to: isAway ? 0 : 1, in: Timing.leaving) }
        self.isAway = isAway
        letThrough()
    }

    // MARK: - The pointer

    private func pointerMoved(isInside: Bool) {
        slips.isPointedAt = isInside
        listing?.cancel()
        guard isInside else { return closeList() }
        listing = Task { [weak self] in
            // Sleeping only fails when the pointer has gone on.
            do { try await Task.sleep(for: Timing.passing) } catch { return }
            if !Task.isCancelled { self?.openList() }
        }
    }

    private func openList() {
        guard list == nil, let panel, let steps = stage?.slip.steps, !steps.isEmpty else { return }
        let list = NSPanel.clear(frame: panel.frame, level: .slip, isClickThrough: true)
        list.title = "What Wisp has done"
        fill(list, with: steps)
        self.list = list
        show(list, for: Timing.leaving)
    }

    private func fill(_ list: NSPanel, with steps: [WorkNews.Step]) {
        guard let panel else { return }
        let size = WorkStepsView.size(for: steps.count)
        let host = NSHostingView(rootView: WorkStepsView(steps: steps))
        host.sizingOptions = []
        host.safeAreaRegions = []
        list.contentView = host
        list.setFrame(CGRect(x: panel.frame.midX - size.width / 2, y: panel.frame.minY - size.height + 2, width: size.width, height: size.height), display: true)
    }

    private func closeList() {
        listing?.cancel()
        list?.close()
        list = nil
    }

    // MARK: - Moving

    /// It stays there, and the next one comes there as well.
    private func drag(to corner: CGPoint) {
        guard let panel else { return }
        closeList()
        let middle = CGPoint(x: corner.x + panel.frame.width / 2, y: corner.y + panel.frame.height / 2), displays = drawings.displays()
        guard let display = displays.first(where: { $0.holds(middle) }) ?? displays.first else { return }
        let usual = WorkSlipPlace.usual(on: display)
        slips.moved = CGVector(dx: corner.x - usual.minX, dy: corner.y - usual.minY)
        guard let frame = WorkSlipPlace(displays: [display], pointer: middle, moved: slips.moved).frame else { return }
        panel.setFrameOrigin(frame.origin)
    }

    /// Its display may be gone, or have another size.
    private func hangAnew() {
        guard let panel, let frame = frame(near: CGPoint(x: panel.frame.midX, y: panel.frame.midY)) else { return }
        closeList()
        panel.setFrame(frame, display: true)
        place.opened(panel)
    }
}
