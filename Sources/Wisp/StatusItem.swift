import AppKit
import Combine
import SwiftUI

/// The menu bar icon and the panel that drops down from it.
///
/// The panel can take typing without making Wisp the active app, so the app the user is asking about keeps its place.
@MainActor
final class StatusItem: NSObject {
    private enum Layout {
        static let gapBelowMenuBar: CGFloat = 6
        static let screenMargin: CGFloat = 8
        /// The menu bar needs a moment after launch before the icon has its final position.
        static let launchDelay: TimeInterval = 0.4
        /// The companion and its label stay within this distance of what they point at, except sideways.
        static let pointingRoom: CGFloat = 60
        static let tallestMenuBar: CGFloat = 60
    }

    private static let setupClosedKey = "setupClosed"

    private let state: AppState
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private lazy var panel = makePanel()
    private var outsideClicks: Any?
    private var phaseWatch: AnyCancellable?

    init(state: AppState) {
        self.state = state
        super.init()

        item.button?.image = Self.icon
        item.button?.toolTip = "Wisp"
        item.button?.target = self
        item.button?.action = #selector(togglePanel)

        // The panel would cover part of the screen the user is about to ask about.
        phaseWatch = state.$phase.sink { [weak self] phase in
            if phase == .listening { self?.hidePanel() }
        }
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
        // Whether the plan is signed in takes a moment to find out.
        await state.connector.finishPlanCheck()
        guard !state.isSetUp, !panel.isVisible else { return }
        let isSettled = state.canAsk && UserDefaults.standard.bool(forKey: Self.setupClosedKey)
        if !isSettled { showPanel() }
    }

    // MARK: - Showing and hiding

    @objc private func togglePanel() {
        if panel.isVisible { dismissPanel() } else { showPanel() }
    }

    func showPanel() {
        state.isPanelOpen = true
        if let content = panel.contentView { place(contentSize: content.fittingSize) }
        panel.makeKeyAndOrderFront(nil)
        watchOutsideClicks()
    }

    func hidePanel() {
        if let outsideClicks { NSEvent.removeMonitor(outsideClicks) }
        outsideClicks = nil
        panel.orderOut(nil)
        state.isPanelOpen = false
    }

    /// Closing the panel by hand, once typing works, ends the setup.
    private func dismissPanel() {
        if state.canAsk { UserDefaults.standard.set(true, forKey: Self.setupClosedKey) }
        hidePanel()
    }

    /// Pictures leave the panel out, so Claude can point at something behind it. Then the panel makes way; the answer is
    /// spoken, and is still there when the panel is opened again.
    private func uncover(_ place: CGPoint) {
        let covered = panel.frame.insetBy(dx: -Layout.pointingRoom, dy: -Layout.pointingRoom)
        if panel.isVisible, covered.contains(place) { hidePanel() }
    }

    /// Closes the panel on a click elsewhere, but not during setup, which sends the user to System Settings and back.
    private func watchOutsideClicks() {
        guard outsideClicks == nil else { return }
        outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, self.state.canAsk, !self.state.permissions.isWaitingForUser else { return }
            // A click on the icon belongs to togglePanel, which would open the panel again if it closed here.
            if let icon = self.iconFrame, icon.contains(NSEvent.mouseLocation) { return }
            self.dismissPanel()
        }
    }

    // MARK: - Panel

    private func makePanel() -> KeyablePanel {
        let view = PanelView(
            state: state,
            onClose: { [weak self] in self?.dismissPanel() },
            onSizeChange: { [weak self] size in
                // Resizing the window inside the layout pass that reported the size would start another one.
                DispatchQueue.main.async { self?.place(contentSize: size) }
            }
        )
        let content = NSHostingView(rootView: view)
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
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.onCancel = { [weak self] in self?.dismissPanel() }
        return panel
    }

    /// Hangs the panel under the icon, inside the screen. macOS can hide the icon when the menu bar is full, and then
    /// the panel goes to the top right corner.
    private func place(contentSize: CGSize) {
        let icon = iconFrame
        guard let screen = item.button?.window?.screen ?? NSScreen.main else { return }
        let area = screen.visibleFrame.insetBy(dx: Layout.screenMargin, dy: 0)
        let wantedX = icon.map { $0.midX - contentSize.width / 2 } ?? area.maxX
        let x = max(area.minX, min(wantedX, area.maxX - contentSize.width))
        let top = min(icon?.minY ?? area.maxY, area.maxY) - Layout.gapBelowMenuBar
        let frame = CGRect(x: x, y: top - contentSize.height, width: contentSize.width, height: contentSize.height)
        guard panel.frame != frame else { return }
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
    }

    /// Nil when macOS has no room for the icon. It then puts it outside of the menu bar.
    private var iconFrame: CGRect? {
        guard let button = item.button, let window = button.window, let screen = window.screen else { return nil }
        let frame = window.convertToScreen(button.convert(button.bounds, to: nil))
        return frame.minY > screen.frame.maxY - Layout.tallestMenuBar ? frame : nil
    }

    // MARK: - Icon

    /// The ember with its core cut out, as a template image so that macOS colors it for the menu bar.
    private static let icon: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { bounds in
            let ember = bounds.insetBy(dx: 3, dy: 1.5)
            let core = ember.insetBy(dx: ember.width * 0.3, dy: ember.height * 0.3).offsetBy(dx: 0, dy: ember.height * 0.14)
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.addPath(EmberShape().path(in: ember).cgPath)
            context.addPath(EmberShape().path(in: core).cgPath)
            context.fillPath(using: .evenOdd)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Wisp"
        return image
    }()
}

/// A borderless panel that accepts typing. Wisp has no menus, so the usual editing shortcuts are handled here.
private final class KeyablePanel: NSPanel {
    var onCancel: (() -> Void)?

    override var canBecomeKey: Bool { true }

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
