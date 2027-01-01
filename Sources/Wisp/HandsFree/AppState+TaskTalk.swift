import Foundation
import WispCore
import WispHandsCore

/// What is heard while Wisp works and nobody holds a key. A noise, a film, a game and other people change nothing: the hands go on while a sentence is still being
/// heard, and only one that was said clearly, close by and as a whole, and that is for Wisp, does anything. `TaskTalk` and `SpokenProof.isClear` say which one is.
extension AppState {
    /// Every look around, while a task goes on and the ear is open.
    func looksAtTaskTalk(at now: HandsFree.Instant) {
        let state = handsFree
        (state.wasWorking, state.workedUntil) = (true, now)
        if let begunAt = state.turn.begunAt, begunAt.duration(to: now) > state.timing.stretch { return listensAnew() }  // that is a film, or people who talk
        guard state.turn.isOver(at: now, .init(tellsSettled: dictation.tellsSettled)) else {
            if state.turn.text.isEmpty, state.openedAt.duration(to: now) > state.timing.stretch, !state.room.isLoud(at: now, within: .seconds(1)) { listensAnew() }
            return
        }
        guard mayBeForTask(state.turn.text), isSaidClearly(state.turn.text, dictation.certainty, state.openedAt) else { return listensAnew() }
        judgesTaskTalk(saidSince: state.openedAt)
    }

    /// The task is over in the middle of a sentence. That was said while it went on, so it is no question now unless it is for Wisp.
    /// Words come later than their sound, so the first ones may only be here a moment after the task, and the rest of the sentence belongs to them.
    /// - Returns: Whether there is, or may be, one that is not.
    func dropsTaskTalk(at now: HandsFree.Instant) -> Bool {
        let state = handsFree
        guard state.wasWorking, let end = state.workedUntil else { return false }
        let first = state.turn.begunAt ?? now, isOlder = end.duration(to: first) < state.timing.wordsBehind
        guard isOlder, state.turn.text.isEmpty || !mayBeForTask(state.turn.text) else {
            state.wasWorking = false
            return false
        }
        if !state.turn.text.isEmpty, state.turn.isOver(at: now, .init(tellsSettled: dictation.tellsSettled)) || first.duration(to: now) > state.timing.stretch {
            state.wasWorking = false
            listensAnew()
        }
        return true
    }

    /// With a game, music or other people around, "stop" is lost in a reading of all of it. So a word that stands out is read by itself, which takes a tenth of a
    /// second, and only "stop" does anything then.
    func listensForStop(_ sound: SpeechEnd.Sound) {
        guard isHandsFree, isActing, press == nil else { return handsFree.word = LoudWord() }
        handsFree.word = handsFree.word.hearing(sound.decibels, until: sound.until)
        guard let range = handsFree.word.found else { return }
        Task {
            guard let (words, certainty) = await dictation.reads(range), isActing, isHandsFree, !isHeld else { return }
            guard isStopAlone(words), certainty ?? 0 >= SpokenProof.certainAlone, !isOwnEcho(words) else { return }
            listensAnew()
            stopsTask(with: Sentence(text: words, isSpoken: true, askedIn: frontPlace))
        }
    }

    /// "Stop" does not wait for the end of anything, but the recognizer has to have stayed with it, and with nothing else before or behind it.
    func stopsIfTheySaidSo() {
        let words = handsFree.turn.text
        guard isStopAlone(words), !handsFree.isFarAway(dictation.loudness), isSaidClearly(words, dictation.certainty, handsFree.openedAt) else { return }
        listensAnew()
        stopsTask(with: Sentence(text: words, isSpoken: true, askedIn: frontPlace))
    }

    private func listensAnew() { opensEar() }

    private func isStopAlone(_ words: String) -> Bool { instant.command(in: words)?.wish == .stop }

    /// Whether a sentence may do anything at all. A small command, such as "louder", needs no name.
    private func mayBeForTask(_ words: String) -> Bool {
        HandsFreeWords.endsIt(words) || TaskTalk.isForWisp(words) || instant.command(in: words) != nil && !InstantWords.leavesTaskAlone(words)
    }

    private func isSaidClearly(_ words: String, _ certainty: Double?, _ start: HandsFree.Instant) -> Bool {
        !handsFree.isFarAway(dictation.loudness) && !isOwnEcho(words) && isSaid(words, by: SpokenProof(voice: handsFree.room.voice(since: start), certainty: certainty), isAtWork: true)
    }

    // MARK: - A whole sentence

    /// All of the sound is read once more, while the ear listens on and the hands go on.
    private func judgesTaskTalk(saidSince start: HandsFree.Instant) {
        let live = handsFree.turn.text, pointer = drawings.isPointerOnPanel ? nil : camera.pointer(), place = frontPlace
        let voice = handsFree.room.voice(since: start), finish = dictation.handsOver()
        Task {
            guard let (final, certainty) = try? await finish() else { return }  // it was stopped, or nothing was understood
            let words = final.trimmingCharacters(in: .whitespacesAndNewlines)
            guard isActing, !isHeld, HandsFreeWords.agree(live, words), mayBeForTask(words), isSaid(words, by: SpokenProof(voice: voice, certainty: certainty), isAtWork: true) else { return }
            await takesTaskTalk(Sentence(text: words, pointer: pointer, isSpoken: true, askedIn: place))
        }
        opensEar()
    }

    private func takesTaskTalk(_ sentence: Sentence) async {
        if stopsWork(sentence) { return stopsTask(with: sentence) }
        let command = instant.command(in: sentence.text, isSpoken: true, askedIn: sentence.askedIn?.app)
        if let work = besideTask(sentence) {
            // Scrolling and keys need the hands for a moment, and the volume does not.
            if let command, command.wish.needsHands, doBesideTask(typed: { work }) { return }
            do { if let news = try await work() { tellBeside(news.words) } } catch { tellBeside(error.localizedDescription) }
            return
        }
        guard TaskTalk.isForWisp(sentence.text) else { return }
        do { _ = try await tellTask(sentence) } catch {}  // it only throws once nobody wants to know any more
    }

    private func stopsTask(with sentence: Sentence) {
        guard isActing else { return }
        var sentence = sentence
        sentence.hasStoppedTask = true
        taskEnd = .words
        stopReply(keepsMarks: true)
        phase = .idle
        // "Stop, and say which one it is."
        if ownAnswer(to: sentence) == nil { ask(sentence.text) }
    }
}

private extension InstantWish {
    /// Whether it uses the mouse or the keyboard, which the task has just now.
    var needsHands: Bool {
        switch self {
        case .volume, .answer(.copy), .stop, .shot: false
        case .scroll, .key, .browserKey, .click, .again, .open, .type, .answer: true
        }
    }
}
