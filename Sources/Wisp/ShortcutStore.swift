import Combine
import Foundation
import os
import WispCore

/// The user's shortcut: keeps it, changes it, and tells what else uses the same keys.
///
/// A change takes effect at once. Until new keys are settled, the old ones stay the shortcut.
@MainActor
final class ShortcutStore: ObservableObject {
    enum Stage: Equatable { case resting, choosing, recording }

    @Published private(set) var shortcut: TalkShortcut
    @Published private(set) var stage = Stage.resting
    /// What is pressed while a new shortcut is recorded.
    @Published private(set) var recorder = ShortcutRecorder()
    /// Why the last keys cannot be the shortcut.
    @Published private(set) var refusal: ShortcutRefusal?
    @Published private(set) var hint: ShortcutHint?
    /// True until the panel has shown that the saved shortcut could not be read.
    @Published private(set) var wasReset: Bool

    let gate: HotkeyGate

    static let defaultsKey = "talkShortcut"
    private static let log = Logger(subsystem: "com.valen.wisp", category: "shortcut")

    private let defaults: UserDefaults
    private let keyboard: Keyboard
    private var taps = DoublePress()
    private var isPanelOpen = false
    private var statusWatch: AnyCancellable?

    init(defaults: UserDefaults, keyboard: Keyboard) {
        let saved = Self.load(from: defaults)
        self.defaults = defaults
        self.keyboard = keyboard
        shortcut = saved ?? .standard
        wasReset = saved == nil && defaults.object(forKey: Self.defaultsKey) != nil
        gate = HotkeyGate(saved ?? .standard, keyboard: keyboard)
        statusWatch = gate.$status.removeDuplicates().sink { [weak self] in self?.findHint(status: $0) }
    }

    // MARK: - Choosing

    /// Shows the choices.
    func change() {
        cancel()
        stage = .choosing
    }

    /// Listens for new keys in the panel. The shortcut is off meanwhile, so that trying keys out asks nothing.
    func record() {
        gate.pause()
        recorder = ShortcutRecorder(takenByMac: keyboard.takenByMac())
        (stage, refusal) = (.recording, nil)
    }

    /// Goes back to the row, with the shortcut as it was.
    func cancel() {
        if stage == .recording { gate.resume() }
        if stage != .resting { stage = .resting }
        if refusal != nil { refusal = nil }
    }

    /// Takes a key event from the panel while recording.
    func hear(_ event: ShortcutRecorder.Event) {
        guard stage == .recording else { return }
        let (next, outcome) = recorder.updated(with: event, keyPresses: keyboard.keyPresses())
        recorder = next
        switch outcome {
        case .chosen(let shortcut): choose(shortcut)
        case .refused(let reason): refuse(reason)
        case .cancelled: cancel()
        case nil: if !next.held.caps.isEmpty { refusal = nil }  // the next try has begun
        }
    }

    func choose(_ next: TalkShortcut) {
        guard gate.use(next) else { return refuse(.notGiven(next.name)) }
        shortcut = next
        save(next)
        (stage, refusal, wasReset) = (.resting, nil, false)
        findHint(status: gate.status)
        Announcer.announce("The shortcut is \(next.name).")
    }

    private func refuse(_ reason: ShortcutRefusal) {
        refusal = reason
        Announcer.announce(reason.reason)
    }

    // MARK: - Using it

    /// Whether this tap is the second of two quick ones, which open the panel.
    func isSecondTap(from start: ContinuousClock.Instant, to end: ContinuousClock.Instant) -> Bool {
        let (next, isDouble) = taps.tapped(from: start, to: end)
        taps = next
        return isDouble
    }

    /// Call this when the panel opens and closes. Closing it ends recording, and what the panel had to say has been said.
    func panelChanged(isOpen: Bool) {
        guard isOpen != isPanelOpen else { return }
        isPanelOpen = isOpen
        if isOpen { return findHint(status: gate.status) }
        cancel()
        guard wasReset else { return }
        wasReset = false
        defaults.removeObject(forKey: Self.defaultsKey)
    }

    private func findHint(status: HotkeyGate.Status) {
        let found = ShortcutHint.find(for: shortcut, status: status, on: keyboard)
        if hint != found { hint = found }
    }

    // MARK: - Saving

    private func save(_ shortcut: TalkShortcut) {
        do {
            defaults.set(try JSONEncoder().encode(shortcut), forKey: Self.defaultsKey)
        } catch {
            Self.log.error("The shortcut could not be saved: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Nil when nothing was saved or it is not a shortcut.
    private static func load(from defaults: UserDefaults) -> TalkShortcut? {
        guard let data = defaults.data(forKey: defaultsKey) else { return nil }
        do {
            return try JSONDecoder().decode(TalkShortcut.self, from: data)
        } catch {
            log.error("The saved shortcut could not be read, so Control and Option are used")
            return nil
        }
    }
}
