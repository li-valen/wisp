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
    /// Why System Settings did not open, in words for the panel.
    @Published private(set) var problem: String?

    let gate: HotkeyGate
    /// Called after the shortcut has changed.
    var onChange: (() -> Void)?
    /// True for a while after the user went to Keyboard settings. The panel stays open, because it says what to do there.
    private(set) var isWaitingForUser = false
    var isFnNeededForF1: Bool { keyboard.isFnNeededForF1() }
    /// Whether the shortcut is being changed, or does not work as it is. The panel then shows it without being asked. An app that
    /// uses the same keys breaks nothing, so that is only a hint.
    var needsUser: Bool {
        stage != .resting || wasReset || hint == .globeKey || [.voiceOver, .refused].contains(gate.status)
    }

    static let defaultsKey = "talkShortcut"
    private static let settingsPoll: Duration = .seconds(1)
    private static let mostPolls = 120
    private static let log = Logger(subsystem: "com.valen.wisp", category: "shortcut")

    private let defaults: UserDefaults
    private let keyboard: Keyboard
    private var taps = TapsInARow()
    private var isPanelOpen = false
    private var statusWatch: AnyCancellable?
    private var settingsWatch: Task<Void, Never>?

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
        refreshHint()
        onChange?()
        Announcer.announce("The shortcut is \(next.name).")
    }

    private func refuse(_ reason: ShortcutRefusal) {
        refusal = reason
        Announcer.announce(reason.reason)
    }

    // MARK: - Using it

    /// How many quick taps there are in a row with this one, see `TapsInARow`.
    func tapsInARow(from start: ContinuousClock.Instant, to end: ContinuousClock.Instant, isAwaited: Bool) -> Int {
        let (next, count) = taps.tapped(from: start, to: end, isAwaited: isAwaited)
        taps = next
        return count
    }

    /// Whether a press that began then would belong to the tap before.
    func isBehindATap(_ start: ContinuousClock.Instant) -> Bool { taps.isFollowed(by: start) }

    /// The last tap has done something by itself, so what follows at once belongs to it.
    func tapIsSpent() { taps = taps.spent }

    /// Call this when the panel opens and closes. Closing it ends recording, and what the panel had to say has been said.
    func panelChanged(isOpen: Bool) {
        guard isOpen != isPanelOpen else { return }
        isPanelOpen = isOpen
        if isOpen { return refreshHint() }
        cancel()
        stopWaiting()
        guard wasReset else { return }
        wasReset = false
        defaults.removeObject(forKey: Self.defaultsKey)
    }

    // MARK: - What else uses the keys

    /// Looks again. Call this when something may have changed outside of Wisp.
    func refreshHint() { findHint(status: gate.status) }

    /// Shows where the Globe key gets its job, and watches for a while whether the user changed it there.
    func openSettings() {
        stopWaiting()
        guard keyboard.openSettings() else {
            Self.log.error("Keyboard settings did not open")
            problem = "System Settings did not open. Open it yourself, under Keyboard."
            return
        }
        isWaitingForUser = true
        settingsWatch = Task { [weak self] in
            for _ in 0..<Self.mostPolls {
                do { try await Task.sleep(for: Self.settingsPoll) } catch { return }  // the panel was closed
                guard !Task.isCancelled, let self else { return }
                self.refreshHint()
                if self.hint != .globeKey { break }
            }
            self?.isWaitingForUser = false
        }
    }

    private func stopWaiting() {
        settingsWatch?.cancel()
        (settingsWatch, isWaitingForUser) = (nil, false)
        if problem != nil { problem = nil }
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
