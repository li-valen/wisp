import AVFoundation
import WispCore

/// The microphone stays open from one question to the next, see OpenMicrophone.swift. Everything else about a question is as ever.
extension Dictation {
    /// The next question opens the microphone, and it is not closed until `letsGo()`.
    /// - Parameters:
    ///   - played: What Wisp's own voice plays, so that it can be taken out. Nil if it has none.
    ///   - onOver: Somebody talks over it, since then.
    func staysOpen(without played: PlayedSound?, onOver: @escaping (ContinuousClock.Instant) -> Void) {
        guard !mayStayOpen else { return }
        mayStayOpen = true
        let voice = OwnVoice(played ?? PlayedSound(sampleRate: OwnVoiceFilter.sampleRate))
        voice.onOver = onOver
        ownVoice = voice
        ears.takesOut(voice)
    }

    func letsGo() {
        guard mayStayOpen else { return }
        mayStayOpen = false
        shuts()
        ownVoice = nil
        ears.takesOut(nil)
    }

    /// It is off from now on, and opens again with the next question.
    func shuts() {
        open?.letGo()
        open = nil
        if session == nil { level = 0 }
    }

    var isOpen: Bool { open != nil }

    /// Whether it can stay open while Wisp talks.
    var hearsOverVoice: Bool { ownVoice != nil && open.map { OwnVoice.fits($0.format) } ?? false }

    func microphone(_ format: AVAudioFormat, _ handlers: OpenMicrophone.Handlers, from start: ContinuousClock.Instant) -> any Microphone {
        guard mayStayOpen else { return ears.microphone(format: format, onAudio: handlers.onAudio, onSound: handlers.onSound, onLive: handlers.onLive) }
        if let open, open.format == format { return open.lend(from: start, to: handlers) }
        open?.letGo()
        let next = OpenMicrophone(format: format, from: ears)
        next.onLevel = { [weak self] in if self?.session == nil { self?.level = $0 } }
        open = next
        return next.lend(from: start, to: handlers)
    }
}

/// For a question whose `Dictation` is gone.
final class Nothing: Microphone {
    func start() {}
    func stop(completion: @escaping @MainActor @Sendable (MicrophoneFeed.Report) -> Void) { DispatchQueue.main.async { completion(MicrophoneFeed.Report(isStopped: true)) } }
}
