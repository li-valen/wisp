import Combine
import Foundation
import WispCore

/// Writing instead of speaking, what Esc does while Wisp talks, and one line in a voice that was just chosen.
extension AppState {
    static let sampleLine = "This is how I sound now."

    private enum Reply {
        static let writing = "Okay, I'll write my answers."
        static let talking = "Okay, I'm talking again."
        static let later = "Okay, as soon as the sound is on."
        static let silent = "The sound of your Mac is off."
    }

    private enum Sample {
        /// A slider that is being dragged has a new speed at every step.
        static let rest: Duration = .milliseconds(300)
        static let poll: Duration = .milliseconds(100)
        /// Later than this, nobody would know why Wisp talks.
        static let longestWait: Duration = .seconds(10)
    }

    /// Whether to speak is settled with the first sentence of an answer, see `Speaker.hearing`.
    func connectVoice(_ hearing: Hearing) {
        let paper = speaker.paper
        hearing.isVoiceWanted = { [defaults] in Switch.speakAnswers.isOn(in: defaults) }
        speaker.hearing = hearing
        hearing.lookAhead(isNew: false)
        paper.onWrite = { Announcer.announce($0, isUrgent: false) }
        paper.makingWay = drawings.handover.$offer.sink { [weak paper] in if case .there = $0 { paper?.makeWay() } }
        // Escape belongs to the app in front for all the rest of the time, also while the marks are still there. It is taken a moment later,
        // because the first sentence shall not wait for that. While Wisp thinks, pressing it twice is the only way to say that it understood something else.
        // For a guest it thinks for as long as the answer takes, and that is nobody's to stop with one key.
        $phase.map { [weak self] in $0 == .speaking || $0 == .thinking && self?.door.guest == nil }.combineLatest($isHandsFree) { $0 || $1 }.removeDuplicates().receive(on: DispatchQueue.main).assign(to: &drawings.$isTalking)
        speaker.onMove = { [weak self, weak drawings] in
            drawings?.voiceMoved()
            self?.worksOn()
        }
        drawings.onSilence = { [weak self] in self?.silence() ?? false }
        drawings.onGivingUp = { [weak self] in self?.giveUpThinking() ?? false }
        connectCaptions()
    }

    /// The voice has said all that there is by now, and the task goes on. The strokes around the ember would say that Wisp still talks.
    func worksOn() { if isActing, phase == .speaking, !speaker.isSpeaking { phase = .thinking } }

    /// `phase` waits a moment longer than the voice, for a sentence that may still come. Nobody can hear that, so an Esc is for the boards then.
    private func silence() -> Bool {
        // Whoever wants quiet wants it from all of it.
        let wasHandsFree = isHandsFree
        endHandsFree()
        guard phase == .speaking, speaker.isSpeaking || draft != nil else { return wasHandsFree }
        cancel()
        return true
    }

    /// Nothing was done or said yet, so nothing of it is left.
    private func giveUpThinking() -> Bool {
        guard phase == .thinking, !isActing, door.guest == nil else { return false }
        drawings.answer.textSince = nil  // or a text that waits for the rest of it would open now
        guide.due = nil  // or it would look again at once
        endAfterStop()
        show("Stopped.")
        return true
    }

    /// "Write your answers", "talk to me again". Returns nil for a question to Claude.
    func voiceAnswer(to sentence: Sentence) -> OwnAnswer? {
        guard let wish = VoiceWords.wish(in: sentence.text) else { return nil }
        let changesNothing = Switch.speakAnswers.isOn(in: defaults) == (wish == .speak)
        if changesNothing || sentence.isAboutScreen, VoiceWords.mayMeanSomethingElse(sentence.text) { return nil }
        defaults.set(wish == .speak, forKey: Switch.speakAnswers.rawValue)
        guard wish == .speak else { return .says(Reply.writing) }
        speaker.hearing.lookAhead(isNew: true)  // what was found for the last answer may not be true any more
        return .says(speaker.hearing.isSilent ? Reply.later : Reply.talking)
    }

    // MARK: - A sample of the voice

    /// Says one line in the voice that was just chosen, also while answers are written: whoever picks a voice wants to hear it. Any
    /// question comes first. It is no answer, so the marks of the last one, the ember and "Do it for me" stay as they are.
    func playSample() {
        if speaker.isSampling { endSample() }
        speaker.sampling?.cancel()
        speaker.sampling = Task { [weak self] in
            do {
                try await self?.waitForSample()
                try await self?.sayTheSample()
            } catch {}  // This only fails when it was cancelled: another voice was chosen, or a question came.
        }
    }

    private func endSample() {
        speaker.stop()
        phase = .idle
    }

    private func waitForSample() async throws {
        try await pause(for: Sample.rest)
        let end = ContinuousClock.now + Sample.longestWait
        while speaker.isVoiceComing, ContinuousClock.now < end { try await pause(for: Sample.poll) }
    }

    private func sayTheSample() async throws {
        guard phase == .idle, !isHeld, !speaker.isVoiceComing else { return }
        let isHeard = await speaker.hearing.isSoundOn()
        try Task.checkCancellation()
        guard phase == .idle, !isHeld else { return }
        guard isHeard else { return notice = Reply.silent }
        phase = .speaking
        speaker.sample(Self.sampleLine)
        try await waitForSpeechToEnd()
        endSample()
    }
}
