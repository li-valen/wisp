import AppKit
import Combine

/// Runs the hotkey only while that is allowed and safe.
///
/// It is off while VoiceOver runs, because every VoiceOver command starts with the same two keys, and while the Mac is
/// locked, when whoever is at the keyboard may not be the person whose conversation this is.
@MainActor
final class HotkeyGate: NSObject, ObservableObject {
    enum Status: Equatable { case ready, notAllowed, voiceOver, locked }

    @Published private(set) var status: Status = .notAllowed

    let hotkey = Hotkey()
    /// Called when the Mac is locked or another user takes over the screen.
    var onLock: (() -> Void)?

    private var isOpen = false
    private var isLocked = false
    private var subscriptions: Set<AnyCancellable> = []

    /// Starts watching for VoiceOver and the lock screen, and turns the hotkey on if it may be.
    func open() {
        isOpen = true
        let distributed = DistributedNotificationCenter.default()
        // Wisp is never the active app, and by default such notifications would wait until it is.
        distributed.addObserver(
            self, selector: #selector(lock), name: .init("com.apple.screenIsLocked"), object: nil,
            suspensionBehavior: .deliverImmediately
        )
        distributed.addObserver(
            self, selector: #selector(unlock), name: .init("com.apple.screenIsUnlocked"), object: nil,
            suspensionBehavior: .deliverImmediately
        )
        let workspace = NSWorkspace.shared
        workspace.notificationCenter.addObserver(
            self, selector: #selector(lock), name: NSWorkspace.sessionDidResignActiveNotification, object: nil
        )
        workspace.notificationCenter.addObserver(
            self, selector: #selector(unlock), name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil
        )
        workspace.publisher(for: \.isVoiceOverEnabled)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &subscriptions)
        refresh()
    }

    /// Turns the hotkey off for good. A hold in progress ends in an interrupt.
    func close() {
        isOpen = false
        hotkey.stop()
    }

    /// Turns the hotkey on or off to match the current state. Never prompts, so a permission poll can call it. Does nothing
    /// before `open()` or after `close()`.
    func refresh() {
        guard isOpen else { return }
        let next = currentStatus()
        if next == .voiceOver || next == .locked { hotkey.stop() }
        if status != next { status = next }
    }

    private func currentStatus() -> Status {
        if isLocked { return .locked }
        if NSWorkspace.shared.isVoiceOverEnabled { return .voiceOver }
        return hotkey.start() ? .ready : .notAllowed
    }

    @objc private func lock() {
        isLocked = true
        refresh()
        onLock?()
    }

    @objc private func unlock() {
        isLocked = false
        refresh()
    }
}
