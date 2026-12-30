import AppKit
import Combine
import SwiftUI

/// The menu bar icon and the panel that drops down from it.
///
/// The panel can take typing without making Wisp the active app, so the app the user is asking about keeps its place.
@MainActor
final class StatusItem: NSObject {
    private enum Layout {
        /// The menu bar needs a moment after launch before the icon has its final position.
        static let launchDelay: TimeInterval = 0.4
        static let tallestMenuBar: CGFloat = 60
    }

    private static let setupClosedKey = "setupClosed"

    private let state: AppState
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private lazy var panel = makePanel()
    private lazy var content = NSHostingView(rootView: panelView(mostHeight: .infinity))
    private var mostHeight = CGFloat.infinity
    /// Where the panel went to make way while it was being typed in. Nil under the icon.
    private var leftEdge: CGFloat?
    /// Where the pointer was when the panel opened. Without an icon, that is the display it opens on.
    private var openedAt = CGPoint.zero
    private var outsideClicks: Any?
    private var subscriptions: Set<AnyCancellable> = []

    init(state: AppState) {
        self.state = state
        super.init()

        state.$isActing.removeDuplicates().sink { [weak self] in self?.item.button?.image = $0 ? Self.iconAtWork : Self.icon }.store(in: &subscriptions)
        item.button?.toolTip = "Wisp"
        item.button?.target = self
        item.button?.action = #selector(togglePanel)

        // The panel would cover part of the screen the user is about to ask about. A quick tap of the keys asks nothing.
        state.onHold = { [weak self] in self?.hidePanel() }
        // It has the keyboard, so steps in the app in front would have to do without it. What is being typed in it stays, and Wisp sends its own keys
        // to the app of the task alone then. A question without steps leaves it open.
        state.onAct = { [weak self] in if let self, !self.panel.isBeingTypedIn { self.hidePanel() } }
        state.onCommand = { [weak self] in self?.hidePanel() }
        state.drawings.$isLending.removeDuplicates().sink { [weak self] in self?.panel.ignoresMouseEvents = $0 }.store(in: &subscriptions)
        state.onPoint = { [weak self] place in self?.uncover(place) }
        // The icon can be hidden, for example behind the notch when the menu bar is full.
        state.onDoublePress = { [weak self] in self?.showPanel() }
        state.drawings.panelFrame = { [weak self] in self.flatMap { $0.panel.isVisible ? $0.panel.frame : nil } }
        openIfSetupIsNeeded()
    }

    /// Covers the first run, and later launches while no question can be asked. Someone who can type questions and closed
    /// the panel does not want the rest of the setup, so it does not come back by itself.
    private func openIfSetupIsNeeded() {
        DispatchQueue.main.asyncAfter(deadline: .now() + Layout.launchDelay) { [weak self] in
            Task { await self?.openUnlessSettled() }
        }
    }

    private func openUnlessSettled() async {
        // Whether there is a key and the plan is signed in takes a moment to find out.
        await state.connector.finishKeyCheck()
        await state.connector.finishPlanCheck()
        guard !panel.isVisible else { return }
        let isSettled = state.isSetUp || (state.canAsk && UserDefaults.standard.bool(forKey: Self.setupClosedKey))
        if isSettled { PanelView.warmUp(for: state) } else { showPanel() }
    }

    // MARK: - Showing and hiding

    @objc private func togglePanel() {
        if panel.isVisible { dismissPanel() } else { showPanel() }
    }

    func showPanel() {
        state.openPanel {
            (leftEdge, openedAt) = (nil, NSEvent.mouseLocation)
            fitToScreen()
            if let content = panel.contentView { place(contentSize: content.fittingSize) }
            panel.makeKeyAndOrderFront(nil)
        }
        tellWhereItIs()
        watchOutsideClicks()
    }

    func hidePanel() {
        if let outsideClicks { NSEvent.removeMonitor(outsideClicks) }
        outsideClicks = nil
        panel.orderOut(nil)
        tellWhereItIs()
        state.drawings.isPanelTyping = false
        state.isPanelOpen = false
    }

    /// Closing the panel by hand, once typing works, ends the setup.
    private func dismissPanel() {
        if state.canAsk { UserDefaults.standard.set(true, forKey: Self.setupClosedKey) }
        hidePanel()
    }

    /// Pictures leave the panel out, so Claude can point at something behind it. Then the panel makes way; the answer is
    /// spoken, and is still there when the panel is opened again. While something is being typed in it, it only moves aside:
    /// without it, the rest of the words would go to the app in front.
    private func uncover(_ place: CGPoint) {
        guard panel.isVisible, PanelPlace.isCovering(place, by: panel.frame) else { return }
        guard panel.isBeingTypedIn else { return hidePanel() }
        guard let left = self.place?.leftEdge(for: panel.frame, beside: place) else { return }
        leftEdge = left
        self.place(contentSize: panel.frame.size)
    }

    /// Closes the panel on a click elsewhere, unless `closesPanel` knows better.
    private func watchOutsideClicks() {
        guard outsideClicks == nil else { return }
        outsideClicks = OutsideClicks.watch { [weak self] in
            guard let self, self.state.closesPanel(clickAt: NSEvent.mouseLocation, icon: self.iconFrame) else { return }
            self.dismissPanel()
        }
    }

    // MARK: - Panel

    private func makePanel() -> KeyablePanel {
        content.sizingOptions = [.intrinsicContentSize]
        let panel = KeyablePanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true
        )
        panel.contentView = content
        panel.title = "Wisp"
        panel.appearance = NSAppearance(named: .aqua)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.allowsToolTipsWhenApplicationIsInactive = true  // Wisp never is the active app
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.onCancel = { [weak self] in self?.state.leavePanel { self?.dismissPanel() } }
        panel.onKeyChange = { [weak self] isKey in self?.state.drawings.isPanelTyping = isKey }
        return panel
    }

    private func panelView(mostHeight: CGFloat) -> PanelView {
        PanelView(
            state: state, mostHeight: mostHeight,
            onClose: { [weak self] in self?.dismissPanel() },
            onSizeChange: { [weak self] size in
                // Resizing the window inside the layout pass that reported the size would start another one.
                DispatchQueue.main.async { self?.place(contentSize: size) }
            }
        )
    }

    private var place: PanelPlace? { PanelPlace(on: Display.all(), icon: iconFrame, openedAt: openedAt) }

    /// Tells the panel how high it may be on the screen that it opens on.
    private func fitToScreen() {
        guard let most = place?.mostHeight, most != mostHeight else { return }
        mostHeight = most
        content.rootView = panelView(mostHeight: most)
    }

    private func place(contentSize: CGSize) {
        fitToScreen()
        guard let frame = place?.frame(for: contentSize, left: leftEdge), panel.frame != frame else { return }
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
        tellWhereItIs()
    }

    /// The slip under the menu bar makes way for it.
    private func tellWhereItIs() { state.drawings.workSlips.panel = state.drawings.panelFrame() }

    /// Nil when macOS has no room for the icon. It then puts it outside of the menu bar.
    private var iconFrame: CGRect? {
        guard let button = item.button, let window = button.window, let screen = window.screen else { return nil }
        let frame = window.convertToScreen(button.convert(button.bounds, to: nil))
        return frame.minY > screen.frame.maxY - Layout.tallestMenuBar ? frame : nil
    }

    // MARK: - Icon

    /// The ember in ink with its core, as a template image so that macOS colors it for the menu bar.
    static let icon = drawIcon(isWorking: false)
    /// The same ember with a small dot at its lower right, for as long as a task goes on.
    static let iconAtWork = drawIcon(isWorking: true)

    private static func drawIcon(isWorking: Bool) -> NSImage {
        let ember = EmberDrawing(size: CGSize(width: 12, height: 15.5), weight: 1.55)
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { bounds in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            context.translateBy(x: (bounds.width - ember.size.width) / 2, y: (bounds.height - ember.size.height) / 2)
            context.addPath(ember.outline.cgPath)
            context.addPath(ember.core.cgPath)
            context.fillPath()
            context.restoreGState()
            guard isWorking else { return true }
            let dot = CGRect(x: bounds.maxX - 5, y: bounds.maxY - 5, width: 4.6, height: 4.6)
            context.setBlendMode(.clear)
            context.fillEllipse(in: dot.insetBy(dx: -1.2, dy: -1.2))
            context.setBlendMode(.normal)
            context.fillEllipse(in: dot)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = isWorking ? "Wisp is working" : "Wisp"
        return image
    }
}

/// A borderless panel that accepts typing. Wisp has no menus, so the usual editing shortcuts are handled here.
class KeyablePanel: NSPanel {
    var onCancel: (() -> Void)?
    /// Called when the panel starts and stops to take the typing.
    var onKeyChange: ((Bool) -> Void)?

    override var canBecomeKey: Bool { true }

    /// Whether there is something in a text field that the user is in.
    var isBeingTypedIn: Bool {
        guard isKeyWindow, let editor = firstResponder as? NSTextView else { return false }
        return editor.isEditable && !editor.string.isEmpty
    }

    override func becomeKey() {
        super.becomeKey()
        onKeyChange?(true)
    }

    override func resignKey() {
        super.resignKey()
        onKeyChange?(false)
    }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        // Keyboards for other scripts give Latin letters while Command is down, which is what menus go by as well.
        let key = (event.characters(byApplyingModifiers: .command) ?? event.charactersIgnoringModifiers)?.lowercased()
        if modifiers == .command, key == "w" {
            onCancel?()
            return true
        }
        if modifiers == .command, key == "q" {
            NSApp.terminate(nil)
            return true
        }
        if let action = Self.editAction(key: key, modifiers: modifiers), edit(action) { return true }
        return super.performKeyEquivalent(with: event)
    }

    /// Makes the check a menu item would get first, so that Copy stays off in the API key field.
    private func edit(_ action: Selector) -> Bool {
        let item = NSMenuItem(title: "", action: action, keyEquivalent: "")
        let validator = firstResponder as? NSUserInterfaceValidations
        guard validator?.validateUserInterfaceItem(item) ?? true else { return false }
        return firstResponder?.tryToPerform(action, with: self) ?? false
    }

    private static func editAction(key: String?, modifiers: NSEvent.ModifierFlags) -> Selector? {
        switch (key, modifiers) {
        case ("x", .command): return #selector(NSText.cut(_:))
        case ("c", .command): return #selector(NSText.copy(_:))
        case ("v", .command): return #selector(NSText.paste(_:))
        case ("a", .command): return #selector(NSText.selectAll(_:))
        case ("z", .command): return Selector(("undo:"))
        case ("z", [.command, .shift]): return Selector(("redo:"))
        default: return nil
        }
    }
}
