import AppKit
import Combine
import SwiftUI

/// The window of the shelf. It takes the keyboard without making Wisp the active app, like Wisp's panel, and makes way for
/// whatever comes next: an opened board, a question, or a click into another app.
@MainActor
final class ShelfWindow {
    private static let screenMargin: CGFloat = 24

    private let state: AppState
    private let willShow: () -> Void
    private let place: WindowPlace
    private var panel: ShelfPanel?
    private var pictures: ShelfPictures?
    private var outsideClicks: Any?
    private var watches: Set<AnyCancellable> = []

    init(state: AppState, willShow: @escaping () -> Void) {
        self.state = state
        self.willShow = willShow
        place = WindowPlace(.shelf, in: state.drawings)
        state.shelf.onShow = { [weak self] in self?.show(search: $0) }
        // While a board is open, macOS hands Escape to the boards and not to this window, so they ask here first.
        state.drawings.closesShelf = { [weak self] in self?.panel?.model.handle(.close) ?? false }
        state.$phase.sink { [weak self] in if $0 == .listening { self?.hide() } }.store(in: &watches)
        // It has the keyboard, so what Wisp types would land in its search field. That goes for a short command as well, which is no task.
        state.drawings.$isActing.sink { [weak self] in if $0 { self?.hide() } }.store(in: &watches)
    }

    func show(search: String) {
        hide()
        // Also while Wisp asks before a risky step: the keyboard belongs to the app in front again right after that.
        guard !state.isActing else { return }
        willShow()
        let room = state.drawings.room
        let pictures = self.pictures.flatMap { $0.room == room ? $0 : nil } ?? ShelfPictures(room: room)
        self.pictures = pictures
        let model = ShelfModel(state: state, search: search, pictures: pictures)
        model.onClose = { [weak self] in self?.hide() }
        let panel = ShelfPanel(model)
        self.panel = panel
        panel.setFrame(Self.frame(), display: true)
        place.opened(panel)
        panel.makeKeyAndOrderFront(nil)
        panel.startSearching()
        outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.hide() }
    }

    func hide() {
        if let outsideClicks { NSEvent.removeMonitor(outsideClicks) }
        outsideClicks = nil
        // One of its own buttons may be what closes it, so it stays alive until that click is over.
        if let panel { DispatchQueue.main.async { panel.close() } }
        panel?.orderOut(nil)
        panel = nil
        place.closed()
    }

    /// In the middle of the screen with the pointer.
    private static func frame() -> CGRect {
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main
        let room = (screen?.visibleFrame ?? CGRect(origin: .zero, size: ShelfView.size)).insetBy(dx: screenMargin, dy: screenMargin)
        return CGRect(center: room, size: CGSize(width: min(ShelfView.size.width, room.width), height: min(ShelfView.size.height, room.height)))
    }
}

/// Sends the arrow keys, Return and Escape to the sheets, also while the search field is being typed in.
final class ShelfPanel: KeyablePanel {
    let model: ShelfModel

    init(_ model: ShelfModel) {
        self.model = model
        super.init(contentRect: CGRect(origin: .zero, size: ShelfView.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        let content = NSHostingView(rootView: ShelfView(model: model))
        content.sizingOptions = []
        contentView = content
        title = "Wisp boards"
        appearance = NSAppearance(named: .aqua)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovableByWindowBackground = true
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        onCancel = { [weak model] in _ = model?.handle(.close) }
    }

    /// Puts the cursor into the search field, so that typing a word is enough.
    func startSearching() {
        contentView?.layoutSubtreeIfNeeded()
        func field(in view: NSView) -> NSTextField? { view as? NSTextField ?? view.subviews.lazy.compactMap(field).first }
        makeFirstResponder(contentView.flatMap(field))
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, !isComposing, let key = Self.key(of: event), model.handle(key) { return }
        super.sendEvent(event)
    }

    /// Return and the arrows choose a character while one is being put together, such as in Japanese.
    private var isComposing: Bool { (firstResponder as? NSTextInputClient)?.hasMarkedText() ?? false }

    static func key(of event: NSEvent) -> ShelfModel.Key? {
        guard event.modifierFlags.intersection([.command, .shift, .option, .control]).isEmpty else { return nil }
        switch event.specialKey {
        case .upArrow: return .up
        case .downArrow: return .down
        case .leftArrow: return .left
        case .rightArrow: return .right
        case .carriageReturn, .enter: return .open
        default: return event.characters == "\u{1B}" ? .close : nil
        }
    }
}
