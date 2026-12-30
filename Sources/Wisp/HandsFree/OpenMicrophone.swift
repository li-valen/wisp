import AVFoundation
import WispCore
import os

/// One microphone that stays open from one question to the next, as in hands-free: opening it anew takes a moment, with a wireless headset a second, and what is
/// said meanwhile would be lost. Each question borrows it. The last two seconds are kept, so that the next one can begin with the first word.
final class OpenMicrophone: @unchecked Sendable {
    struct Handlers {
        let onAudio: MicrophoneFeed.AudioHandler
        let onSound: MicrophoneFeed.SoundHandler
        let onLive: MicrophoneFeed.LiveHandler
    }

    private struct State {
        var kept: [(buffer: AVAudioPCMBuffer, arrived: ContinuousClock.Instant)] = []
        var onAudio: MicrophoneFeed.AudioHandler?
        var hasAudio = false
    }

    /// More than a first word needs, and gone right after that.
    static let memory: Duration = .seconds(2)

    let format: AVAudioFormat
    private let state = OSAllocatedUnfairLock(uncheckedState: State())
    // Only used on the main thread.
    private var microphone: (any Microphone)?
    private var borrower: (id: Int, handlers: Handlers)?
    private var lastID = 0
    private var sounds: [SpeechEnd.Sound] = []
    private var isLive = false, isGoing = false
    /// How loud it is while nobody borrows it.
    @MainActor var onLevel: ((Double) -> Void)?
    /// Every piece of it, whoever borrows it.
    @MainActor var onEverySound: ((SpeechEnd.Sound) -> Void)?

    @MainActor
    init(format: AVAudioFormat, from ears: any Ears) {
        self.format = format
        let microphone = ears.microphone(
            format: format, onAudio: { [weak self] in self?.hear($0) }, onSound: { [weak self] in self?.hear($0) }, onLive: { [weak self] in self?.live($0) }
        )
        self.microphone = microphone
        microphone.start()
    }

    /// Closes it once nobody needs it any more. The last words of a question may still be on their way.
    @MainActor
    func letGo() {
        isGoing = true
        if borrower == nil { close() }
    }

    @MainActor
    private func close() {
        microphone?.stop { _ in }
        microphone = nil
        sounds = []
        state.withLockUnchecked { $0 = State() }
    }

    // MARK: - Borrowing it

    /// - Parameter start: From when on it is heard. What is older than `memory` is gone.
    @MainActor
    func lend(from start: ContinuousClock.Instant, to handlers: Handlers) -> any Microphone { Lent(self, from: start, handlers) }

    @MainActor
    fileprivate func begin(from start: ContinuousClock.Instant, _ handlers: Handlers) -> Int {
        lastID += 1
        borrower = (lastID, handlers)
        // On the lock, so that no piece comes twice or out of its turn.
        state.withLockUnchecked { state in
            state.kept.filter { $0.arrived > start }.forEach { handlers.onAudio($0.buffer) }
            state.onAudio = handlers.onAudio
        }
        if isLive { handlers.onLive(true) }
        sounds.filter { $0.until > start }.forEach(handlers.onSound)
        return lastID
    }

    /// - Returns: Whether any sound has come from it at all.
    @MainActor
    fileprivate func end(_ id: Int) -> Bool {
        let hasAudio = state.withLockUnchecked { state in
            if borrower?.id == id { state.onAudio = nil }
            return state.hasAudio
        }
        guard borrower?.id == id else { return hasAudio }
        borrower = nil
        if isGoing { close() }
        return hasAudio
    }

    /// What it has heard in between, if that is not longer ago than `memory`.
    @MainActor
    func sound(in range: ClosedRange<ContinuousClock.Instant>) -> [AVAudioPCMBuffer] {
        let kept = state.withLockUnchecked { $0.kept }
        // A piece arrives some time after it was made, and always by as much.
        guard let arrived = kept.last?.arrived, let made = sounds.last?.until else { return [] }
        let late = made.duration(to: arrived)
        return kept.filter { range.contains($0.arrived - late) }.map(\.buffer)
    }

    // MARK: - What comes from it

    /// On the thread of the microphone.
    private func hear(_ buffer: AVAudioPCMBuffer) {
        state.withLockUnchecked { state in
            state.hasAudio = true
            state.onAudio?(buffer)
            let now = ContinuousClock.now
            state.kept = state.kept.filter { $0.arrived.duration(to: now) < Self.memory } + [(buffer, now)]
        }
    }

    @MainActor
    private func hear(_ sound: SpeechEnd.Sound) {
        sounds = sounds.filter { $0.until.duration(to: sound.until) < Self.memory } + [sound]
        if let borrower { borrower.handlers.onSound(sound) } else { onLevel?(sound.level) }
        onEverySound?(sound)
    }

    @MainActor
    private func live(_ isLive: Bool) {
        self.isLive = isLive
        borrower?.handlers.onLive(isLive)
    }
}

/// It for one question.
private final class Lent: Microphone {
    private let open: OpenMicrophone, from: ContinuousClock.Instant, handlers: OpenMicrophone.Handlers
    @MainActor private var id: Int?

    init(_ open: OpenMicrophone, from: ContinuousClock.Instant, _ handlers: OpenMicrophone.Handlers) { (self.open, self.from, self.handlers) = (open, from, handlers) }

    /// `Dictation` calls both on the main thread.
    func start() { MainActor.assumeIsolated { id = open.begin(from: from, handlers) } }

    func stop(completion: @escaping @MainActor @Sendable (MicrophoneFeed.Report) -> Void) {
        let hasAudio = MainActor.assumeIsolated { id.map(open.end) ?? false }
        DispatchQueue.main.async { completion(MicrophoneFeed.Report(isStopped: true, hasAudio: hasAudio)) }
    }
}
