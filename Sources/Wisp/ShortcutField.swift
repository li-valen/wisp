import AppKit
import SwiftUI
import WispCore

/// Listens for keys while a new shortcut is recorded, from its appearance until it is gone.
///
/// It hears only what is typed into the panel, because its monitor is one for Wisp's own events. As soon as the panel loses
/// the keyboard or something else is clicked, recording ends.
struct ShortcutField: NSViewRepresentable {
    let onKeys: (ShortcutRecorder.Event) -> Void
    let onLeave: () -> Void

    func makeNSView(context: Context) -> KeyCatcher { KeyCatcher(onKeys: onKeys, onLeave: onLeave) }
    func updateNSView(_ view: KeyCatcher, context: Context) {}
}

final class KeyCatcher: NSView {
    private let onKeys: (ShortcutRecorder.Event) -> Void
    private let onLeave: () -> Void
    private var monitor: Any?
    private var keyWatch: NSObjectProtocol?

    init(onKeys: @escaping (ShortcutRecorder.Event) -> Void, onLeave: @escaping () -> Void) {
        (self.onKeys, self.onLeave) = (onKeys, onLeave)
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("made in code only") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stop()
        if let window { start(in: window) }
    }

    private func start(in window: NSWindow) {
        monitor = NSEvent.addLocalMonitorForEvents(
            matching: [.flagsChanged, .keyDown, .keyUp, .leftMouseDown, .rightMouseDown]
        ) { [weak self, weak window] event in
            guard let self, let window, window.isKeyWindow else { return event }
            return self.isTaken(event) ? nil : event
        }
        keyWatch = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: window, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.onLeave() } }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let keyWatch { NotificationCenter.default.removeObserver(keyWatch) }
        (monitor, keyWatch) = (nil, nil)
    }

    /// Whether the event ends here. Keys do, so that nothing is typed into a field or pressed meanwhile. Clicks go on to what
    /// was clicked, and one beside the row ends recording.
    func isTaken(_ event: NSEvent) -> Bool {
        switch event.type {
        case .leftMouseDown, .rightMouseDown:
            if !bounds.contains(convert(event.locationInWindow, from: nil)) || event.window !== window { onLeave() }
            return false
        default:
            if let keys = Self.keys(in: event) { onKeys(keys) }
            return true
        }
    }

    /// Nil for the repeats of a key that stays down.
    static func keys(in event: NSEvent) -> ShortcutRecorder.Event? {
        // Both kinds of flags have the same bits, the sides included.
        let flags = CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue))
        switch event.type {
        case .flagsChanged: return event.keyCode == capsLock ? .capsLock : .modifiers(flags)
        case .keyDown:
            guard !event.isARepeat else { return nil }
            return .keyDown(OrdinaryKey(code: event.keyCode, typed: event.characters(byApplyingModifiers: []) ?? ""), flags)
        case .keyUp: return .keyUp(event.keyCode)
        default: return nil
        }
    }

    private static let capsLock: UInt16 = 57
}
