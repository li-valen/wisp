import AppKit
import Combine
import WispCore

/// Runs the hotkey only while that is allowed and safe.
///
/// It is off while VoiceOver runs if the shortcut has Control and Option, because every VoiceOver command starts with those
/// two, and while the Mac is locked, when whoever is at the keyboard may not be the person whose conversation this is.
@MainActor
final class HotkeyGate: NSObject, ObservableObject {
    /// `refused` is for an ordinary key that macOS does not hand over.
    enum Status: Equatable { case ready, notAllowed, voiceOver, locked, refused }

    @Published private(set) var status: Status = .notAllowed

    let hotkey: Hotkey
    /// Called when the Mac is locked or another user takes over the screen.
    var onLock: (() -> Void)?
    /// Called right before the Mac sleeps.
    var onSleep: (() -> Void)?

    private var isOpen = false
    private var isLocked = false
    /// While a new shortcut is recorded. The status stays what it was.
    private var isPaused = false
    private let keyboard: Keyboard
    private var subscriptions: Set<AnyCancellable> = []

    init(_ shortcut: TalkShortcut, keyboard: Keyboard) {
        self.keyboard = keyboard
        hotkey = Hotkey(shortcut, keyboard: keyboard)
    }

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
        workspace.notificationCenter.addObserver(self, selector: #selector(sleep), name: NSWorkspace.willSleepNotification, object: nil)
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

    /// Stops listening until `resume()` or `use(_:)`. A hold in progress ends in an interrupt.
    func pause() {
        isPaused = true
        hotkey.stop()
    }

    func resume() {
        isPaused = false
        refresh()
    }

    /// Changes the keys at once. Returns false when macOS does not hand over the key, and then everything stays as it was.
    func use(_ shortcut: TalkShortcut) -> Bool {
        let (old, wasPaused) = (hotkey.shortcut, isPaused)
        hotkey.use(shortcut)
        resume()
        guard status == .refused else { return true }
        hotkey.use(old)
        resume()
        if wasPaused { pause() }
        return false
    }

    /// Turns the hotkey on or off to match the current state. Never prompts, so a permission poll can call it. Does nothing
    /// before `open()` or after `close()`.
    func refresh() {
        guard isOpen, !isPaused else { return }
        let next = currentStatus()
        if next == .voiceOver || next == .locked { hotkey.stop() }
        if status != next { status = next }
    }

    private func currentStatus() -> Status {
        if isLocked { return .locked }
        if hotkey.shortcut.clashesWithVoiceOver, keyboard.isVoiceOverOn() { return .voiceOver }
        if hotkey.start() { return .ready }
        return hotkey.shortcut.key == nil ? .notAllowed : .refused
    }

    @objc private func lock() {
        isLocked = true
        refresh()
        onLock?()
    }

    @objc private func sleep() { onSleep?() }

    @objc private func unlock() {
        isLocked = false
        refresh()
    }
}
