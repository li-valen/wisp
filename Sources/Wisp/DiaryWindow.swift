import AppKit
import Combine
import SwiftUI

/// The window with the questions. Like the shelf it takes the keyboard without making Wisp the active app, and makes way for whatever
/// comes next: a question, a task, or a click into another app.
@MainActor
final class DiaryWindow {
    private static let screenMargin: CGFloat = 24

    private let state: AppState
    private let willShow: () -> Void
    private let onAsk: () -> Void
    private var panel: DiaryPanel?
    private var outsideClicks: Any?
    private var watches: Set<AnyCancellable> = []

    /// Make it after the window of the shelf, because both want to hear of Escape.
    /// - Parameter onAsk: Called once a question is back in the question field, to show that.
    init(state: AppState, willShow: @escaping () -> Void, onAsk: @escaping () -> Void) {
        (self.state, self.willShow, self.onAsk) = (state, willShow, onAsk)
        state.diary.onShow = { [weak self] in self?.show() }
        // While a board is open, macOS hands Escape to the boards and not to this window, so they ask here first.
        let closesShelf = state.drawings.closesShelf
        state.drawings.closesShelf = { [weak self] in self?.panel?.model.handle(.close) ?? closesShelf() }
        state.$phase.sink { [weak self] in if $0 == .listening { self?.hide() } }.store(in: &watches)
        // It has the keyboard, so what Wisp types would land in its search field.
        state.$isActing.sink { [weak self] in if $0 { self?.hide() } }.store(in: &watches)
        state.diary.$isOn.sink { [weak self] in if !$0 { self?.hide() } }.store(in: &watches)
    }

    func show() {
        hide()
        guard !state.isActing else { return }
        willShow()
        let model = DiaryModel(state: state)
        model.onClose = { [weak self] in self?.hide() }
        model.onAsk = { [weak self] in self?.ask($0) }
        let panel = DiaryPanel(model)
        self.panel = panel
        panel.setFrame(Self.frame(), display: true)
        panel.makeKeyAndOrderFront(nil)
        panel.startSearching()
        outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.hide() }
    }

    func hide() {
        guard let panel else { return }
        if let outsideClicks { NSEvent.removeMonitor(outsideClicks) }
        (self.panel, outsideClicks) = (nil, nil)
        state.diary.endUndo()
        panel.orderOut(nil)
        // One of its own buttons may be what closes it, so it stays alive until that click is over.
        DispatchQueue.main.async { panel.close() }
    }

    private func ask(_ question: String) {
        hide()
        state.typed.text = question
        onAsk()
    }

    /// In the middle of the screen with the pointer.
    private static func frame() -> CGRect {
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main
        let room = (screen?.visibleFrame ?? CGRect(origin: .zero, size: DiaryView.size)).insetBy(dx: screenMargin, dy: screenMargin)
        return CGRect(center: room, size: CGSize(width: min(DiaryView.size.width, room.width), height: min(DiaryView.size.height, room.height)))
    }
}

/// Sends the arrow keys, Return and Escape to the list, also while the search field is being typed in.
final class DiaryPanel: KeyablePanel {
    let model: DiaryModel

    init(_ model: DiaryModel) {
        self.model = model
        super.init(contentRect: CGRect(origin: .zero, size: DiaryView.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        let content = NSHostingView(rootView: DiaryView(model: model))
        content.sizingOptions = []
        contentView = content
        title = "Wisp questions"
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
        if event.type == .keyDown, !isComposing, let key = ShelfPanel.key(of: event), model.handle(key) { return }
        super.sendEvent(event)
    }

    /// Return and the arrows choose a character while one is being put together, such as in Japanese.
    private var isComposing: Bool { (firstResponder as? NSTextInputClient)?.hasMarkedText() ?? false }
}
