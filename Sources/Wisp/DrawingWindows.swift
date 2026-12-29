import AppKit
import Combine
import SwiftUI
import WispCanvas
import WispPlayer

/// Shows what `Drawings` holds: one click-through window for each screen with marks, and one for each board.
///
/// No window exists while there is nothing to show, so an answer without a drawing costs nothing.
@MainActor
final class DrawingWindows {
    private let drawings: Drawings
    private let escape = EscapeKey()
    private var esc = SilencingEsc()
    private let scrolling = ScrollWatch()
    private let watch = WindowWatch()
    private let slip: SlipWindow, workSlip: WorkSlipWindow, tick: GuideTickWindow
    private let marks = MarkWindows(), outline = MarkWindows()
    private var boards: [OpenBoard.ID: BoardWindow] = [:]
    /// The board under the pointer, which is the one that Escape closes.
    private var hovered: OpenBoard.ID?
    private var subscriptions: Set<AnyCancellable> = []

    init(_ drawings: Drawings) {
        self.drawings = drawings
        slip = SlipWindow(drawings.handover)
        workSlip = WorkSlipWindow(drawings)
        tick = GuideTickWindow(drawings)
        escape.onPress = { [weak self] in self.map { $0.esc = $0.drawings.escape(over: $0.hovered, after: $0.esc) } }
        scrolling.onScroll = { [weak self] in self?.drawings.scrolled(at: $0) }
        watch.numbers = { [drawings] in drawings.keeper.windows }
        watch.onLook = { [weak self] in self?.drawings.looked(at: $0) }
        // @Published announces a value before storing it, so only the value passed in is current.
        drawings.$screens.sink { [weak self] in self?.show($0) }.store(in: &subscriptions)
        drawings.keeper.$kept.sink { [weak self] kept in self.map { $0.show($0.drawings.screens, kept: kept) } }.store(in: &subscriptions)
        drawings.keeper.$hidden.sink { [weak self] hidden in self.map { $0.show($0.drawings.screens, hidden: hidden) } }.store(in: &subscriptions)
        drawings.$outline.sink { [weak self] in self?.outline.show([$0].compactMap { $0 }, kept: [], hidden: []) }.store(in: &subscriptions)
        drawings.$boards.sink { [weak self] in self?.show($0) }.store(in: &subscriptions)
        drawings.$isPanelTyping.sink { [weak self] in self?.takeEscape(isPanelTyping: $0) }.store(in: &subscriptions)
        drawings.$isActing.removeDuplicates().sink { [weak self] in self?.standBack($0) }.store(in: &subscriptions)
        drawings.$isTalking.removeDuplicates().sink { [weak self] in self?.takeEscape(isTalking: $0) }.store(in: &subscriptions)
        drawings.$isLending.removeDuplicates().sink { [weak self] isLending in
            self?.boards.values.forEach { $0.letsThrough = isLending }
        }.store(in: &subscriptions)
        drawings.motion.$isMoving.removeDuplicates().sink { [weak self] in self?.takeEscape(isMoving: $0) }.store(in: &subscriptions)
        drawings.$isAhead.removeDuplicates().sink { [weak self] isAhead in
            self.map { $0.look(after: $0.drawings.screens, kept: $0.drawings.keeper.kept, isAhead: isAhead) }
        }.store(in: &subscriptions)
        drawings.$watchers.removeDuplicates().sink { [weak self] watchers in
            self.map { $0.look(after: $0.drawings.screens, kept: $0.drawings.keeper.kept, watchers: watchers) }
        }.store(in: &subscriptions)
        drawings.$marksTakeEscape.sink { [weak self] in self?.takeEscape(forMarks: $0) }.store(in: &subscriptions)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.drawings.displaysChanged() }.store(in: &subscriptions)
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
            .sink { [weak self] _ in
                self?.drawings.desktopChanged()
                self?.watch.lookAgain()
            }.store(in: &subscriptions)
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .compactMap { $0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication }
            .sink { [weak self] in
                if let app = FrontApp.process(of: $0) { self?.drawings.appActivated(app) }
                self?.watch.lookAgain()
            }.store(in: &subscriptions)
    }

    // MARK: - Marks

    private func show(_ screens: [DrawnScreen], kept: [KeptMarks]? = nil, hidden: Set<UUID>? = nil) {
        let (kept, hidden) = (kept ?? drawings.keeper.kept, hidden ?? drawings.keeper.hidden)
        marks.show(screens, kept: kept, hidden: hidden)
        look(after: screens, kept: kept)
        takeEscape(on: screens.filter { !hidden.contains($0.layer) }, keeping: kept)
    }

    /// For as long as something is marked, waits for its words or for its return, it matters whether the windows move and whether somebody scrolls in them.
    private func look(after screens: [DrawnScreen], kept: [KeptMarks], isAhead: Bool? = nil, watchers: Set<Drawings.Watcher>? = nil) {
        let isNeeded = Self.watches(screens, kept: kept, isAhead: isAhead ?? drawings.isAhead, watchers: watchers ?? drawings.watchers)
        watch.set(isOn: isNeeded)
        scrolling.set(isOn: isNeeded)
    }

    static func watches(_ screens: [DrawnScreen], kept: [KeptMarks], isAhead: Bool, watchers: Set<Drawings.Watcher>) -> Bool {
        screens.hasMarks || !kept.isEmpty || isAhead || !watchers.isEmpty
    }

    // MARK: - Boards

    private func show(_ open: [OpenBoard]) {
        for (id, window) in boards where !open.contains(where: { $0.id == id }) {
            window.close()
            boards[id] = nil
            if hovered == id { hovered = nil }
        }
        for board in open {
            if let window = boards[board.id] {
                window.update(board)
            } else {
                let window = BoardWindow(board, drawings: drawings) { [weak self] isOver in
                    self?.pointerMoved(over: isOver ? board.id : nil, from: board.id)
                }
                window.letsThrough = drawings.isLending
                boards[board.id] = window
            }
        }
        takeEscape(for: open)
    }

    private func pointerMoved(over id: OpenBoard.ID?, from old: OpenBoard.ID) {
        guard id != nil || hovered == old else { return }
        hovered = id
        takeEscape()
    }

    /// While Wisp acts, Escape goes to the app in front: a step may press it, and pressed twice it stops Wisp. Afterwards the boards are where the
    /// pointer may be by now.
    private func standBack(_ isActing: Bool) {
        let pointer = NSEvent.mouseLocation
        if !isActing, drawings.isStoppedByEscape { esc = SilencingEsc(stoppedAt: .now) }
        hovered = isActing ? nil : drawings.boards.last { $0.frame.contains(pointer) }?.id
        takeEscape(isActing: isActing)
    }

    /// Pass what is about to be stored. The rest is taken from `drawings`.
    /// - Parameter screens: Those whose marks can be seen.
    private func takeEscape(
        for open: [OpenBoard]? = nil, on screens: [DrawnScreen]? = nil, keeping kept: [KeptMarks]? = nil, forMarks: Bool? = nil,
        isPanelTyping: Bool? = nil, isActing: Bool? = nil, isTalking: Bool? = nil, isMoving: Bool? = nil
    ) {
        let screens = screens ?? drawings.screens.filter(drawings.keeper.canSee)
        let isForMarks = drawings.isDark(on: screens) || (forMarks ?? drawings.marksTakeEscape) && drawings.hasLastingMarks(on: screens)
            || (kept ?? drawings.keeper.kept).contains { $0.isInSight && !$0.isGuides }  // whoever is guided needs the key for menus
        escape.set(isOn: Self.takesEscape(
            for: open ?? drawings.boards, isPointerOnBoard: hovered != nil, isForMarks: isForMarks,
            isPanelTyping: isPanelTyping ?? drawings.isPanelTyping, isActing: isActing ?? drawings.isActing,
            isTalking: isTalking ?? drawings.isTalking, isMoving: isMoving ?? drawings.motion.isMoving
        ))
    }

    /// A pinned board can stay for hours, and the app in front needs its Escape key. So that board only takes it while the
    /// pointer is on it, and the marks of a proof check, which stay for minutes, only for a while. Wisp's own panel comes before all
    /// of them, or Escape would close a board and leave the panel open. While Wisp acts, none of them gets it. While it talks, it is always
    /// taken, and silences Wisp before it closes anything. The same goes for a movement, which it ends, but not for one that was paused.
    static func takesEscape(
        for open: [OpenBoard], isPointerOnBoard: Bool, isForMarks: Bool = false, isPanelTyping: Bool, isActing: Bool = false,
        isTalking: Bool = false, isMoving: Bool = false
    ) -> Bool {
        !isPanelTyping && !isActing && (isTalking || isMoving || isPointerOnBoard || isForMarks || open.contains { !$0.isPinned })
    }
}

// MARK: - One board

@MainActor
private final class BoardWindow {
    /// The paper takes a moment to reach a new size, and the shadow is cut from what is drawn.
    private static let shadowDelay: Duration = .milliseconds(350)

    private let panel: NSPanel
    private let stage: BoardStage
    private let drawings: Drawings
    private var shadow: Task<Void, Never>?

    /// Whether clicks go to what lies behind it.
    var letsThrough: Bool {
        get { panel.ignoresMouseEvents }
        set {
            guard newValue != letsThrough else { return }
            panel.ignoresMouseEvents = newValue
            // The pointer came and went meanwhile without a word.
            if !newValue { stage.watchPointer(isInside: panel.frame.contains(NSEvent.mouseLocation)) }
        }
    }

    init(_ board: OpenBoard, drawings: Drawings, onHover: @escaping (Bool) -> Void) {
        self.drawings = drawings
        stage = BoardStage(BoardCard(board, in: drawings))
        panel = .clear(frame: board.frame, level: .board, isClickThrough: false)
        panel.title = "Wisp board"
        panel.hasShadow = true
        panel.contentView = stage
        panel.setFrame(board.frame, display: false)
        stage.onHover = onHover
        stage.onMove = { drawings.move(board.id, to: $0) }
        stage.onClick = { drawings.clicked(board.id, at: $0) }
        stage.player = { drawings.motion.player(for: board.id) }
        stage.onPress = { drawings.noteMotion(on: board.id) }
        panel.orderFrontRegardless()
        renewShadow()
    }

    func update(_ board: OpenBoard) {
        stage.host.rootView = BoardCard(board, in: drawings)
        guard panel.frame != board.frame else { return }
        let isResized = panel.frame.size != board.frame.size
        panel.setFrame(board.frame, display: true)
        if isResized { renewShadow() }
    }

    func close() {
        shadow?.cancel()
        panel.close()
    }

    private func renewShadow() {
        panel.invalidateShadow()
        shadow?.cancel()
        shadow = Task { [weak self] in
            // Sleeping only fails when a newer size took over, which renews the shadow itself.
            do { try await Task.sleep(for: Self.shadowDelay) } catch { return }
            self?.panel.invalidateShadow()
        }
    }
}

/// Holds a board and moves its window when the paper is dragged. The buttons work without a first click to wake the window.
@MainActor
final class BoardStage: NSView {
    let host: FirstClickHost<BoardCard>
    var onHover: ((Bool) -> Void)?
    var onMove: ((CGPoint) -> Void)?
    /// The paper was clicked and not dragged, so many points from its top left corner.
    var onClick: ((CGPoint) -> Void)?
    /// What moves on it, and what to do when one of its controls was pressed.
    var player: () -> StagePlayer? = { nil }
    var onPress: (() -> Void)?
    /// On the desktop. The place in the event is no use, because the window it is measured in moves.
    var pointer: () -> CGPoint = { NSEvent.mouseLocation }
    /// From the corner of the window to the pointer, while the paper is held.
    private var grip: CGVector?
    /// The button went down on the controls of what moves.
    private var isOnStrip = false
    /// Where the button went down. Nil once the paper was dragged.
    private var pressedAt: CGPoint?
    /// A hand is never quite still during a click.
    private static let clickRoom: CGFloat = 3

    init(_ card: BoardCard) {
        host = FirstClickHost(rootView: card)
        host.sizingOptions = []
        host.safeAreaRegions = []
        super.init(frame: .zero)
        host.autoresizingMask = [.width, .height]
        addSubview(host)
        watchPointer(isInside: false)
    }

    /// Reports when the pointer comes and goes.
    /// - Parameter isInside: Whether it is there already, so that it is noticed when it leaves.
    func watchPointer(isInside: Bool) {
        trackingAreas.forEach(removeTrackingArea)
        let options: NSTrackingArea.Options = [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect]
        addTrackingArea(NSTrackingArea(rect: .zero, options: isInside ? options.union(.assumeInside) : options, owner: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("BoardStage is only made in code") }

    /// The buttons get their clicks, the paper is for dragging, and the strip next to the buttons is not there.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let place = convert(point, from: superview)
        guard bounds.contains(place) else { return nil }
        if place.y < bounds.maxY - BoardCard.strip { return self }
        return place.x >= bounds.maxX - host.rootView.buttonsWidth ? super.hitTest(point) : nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let corner = window?.frame.origin else { return }
        let pointer = pointer()
        isOnStrip = player()?.press(at: onPaper(pointer)) == true
        guard !isOnStrip else { return onPress?() ?? () }
        grip = CGVector(dx: pointer.x - corner.x, dy: pointer.y - corner.y)
        pressedAt = pointer
    }

    override func mouseDragged(with event: NSEvent) {
        if isOnStrip { return player()?.drag(to: onPaper(pointer())) ?? () }
        guard let grip else { return }
        let pointer = pointer()
        if let start = pressedAt, hypot(pointer.x - start.x, pointer.y - start.y) < Self.clickRoom { return }
        pressedAt = nil
        onMove?(CGPoint(x: pointer.x - grip.dx, y: pointer.y - grip.dy))
    }

    override func mouseUp(with event: NSEvent) {
        if isOnStrip { player()?.release() }
        if let pressedAt { onClick?(onPaper(pressedAt)) }
        (grip, pressedAt, isOnStrip) = (nil, nil, false)
    }

    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseMoved(with event: NSEvent) { player()?.pointerMoved(to: onPaper(pointer())) }

    override func mouseExited(with event: NSEvent) {
        player()?.pointerMoved(to: nil)
        onHover?(false)
    }

    /// A place on the desktop as one on the sheet, from its top left corner. The sheet stands at the right of its window.
    private func onPaper(_ place: CGPoint) -> CGPoint {
        guard let frame = window?.frame else { return .zero }
        return CGPoint(x: place.x - (frame.maxX - host.rootView.paper.width), y: frame.maxY - BoardCard.strip - place.y)
    }
}

/// Its buttons work with the first click, although another app is in front.
final class FirstClickHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
