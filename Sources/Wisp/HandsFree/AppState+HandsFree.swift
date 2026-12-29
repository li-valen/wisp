import Foundation
import HeadStartCore
import WispCore
import WispHandsCore
import os

/// Talking without holding a key. Three quick taps of the shortcut begin it. Then the microphone is open whenever Wisp itself is quiet, a question goes out once
/// its sentence is over, and after the answer Wisp listens again. For everything behind the first word it is a hold like any other: the same head start, the same
/// way into a task that goes on, the same way to what Wisp answers by itself.
extension AppState {
    static let wordsForNoSound = "Nothing comes from the microphone, so I stopped listening."
    static let wordsForEndlessTalk = "Somebody talks all the time, so I stopped listening."
    static let wordsForThisMacOnly = "Without holding the keys I only listen in a language that this Mac understands by itself."
    private static let hintKey = "handsFreeHints"
    private static let mostHints = 3
    private static let heldUp: Duration = .milliseconds(60)

    var wordsForListening: String { "I'm listening. Tap \(shortcutName) to stop." }

    // MARK: - Beginning and ending

    func startHandsFree() {
        guard !isHandsFree, !isShutDown else { return }
        if !isActing, isAnswering || speaker.isSpeaking { cancel() }
        dismissFailure()
        refreshSetup()
        if let problem = setupProblem(for: .speaking) { return cannotListen(problem) }
        // For a question macOS may send the sound to Apple. Not for a whole room and all that is said there.
        if case .throughApple = dictation.way() { return cannotListen(Problem(Self.wordsForThisMacOnly)) }
        handsFree.begins()
        isHandsFree = true
        if mayListen(at: .now), !opensEar() { return }  // while its own voice sounds, it opens after that
        cues.play(.listen)
        tellHowToEndIt()
        if !isActing { connector.warm(model: model, system: system) }
        hands.getReady()
        handsFree.loop = Task { [weak self, poll = handsFree.timing.poll] in
            while !Task.isCancelled, let self, isHandsFree {
                looksAround(at: .now)
                do { try await Task.sleep(for: poll) } catch { return }
            }
        }
    }

    /// - Parameter words: Why, if they did not end it themselves.
    func endHandsFree(saying words: String? = nil) {
        guard isHandsFree else { return }
        isHandsFree = false
        handsFree.loop?.cancel()
        if press?.way == .handsFree { abandonListening() }
        closesEar()
        cues.play(.heard)
        if notice == wordsForListening { notice = nil }
        if let words { showNews(words) }
    }

    /// A task has nothing to do with it: it goes on, and so does its slip with Stop.
    private func cannotListen(_ problem: Problem) {
        if isActing { tellBeside(problem.message) } else { fail(problem) }
    }

    /// The first few times, and always while the ember is hidden: then no ring says it.
    private func tellHowToEndIt() {
        let count = defaults.integer(forKey: Self.hintKey)
        guard count < Self.mostHints || isHidden else { return }
        defaults.set(count + 1, forKey: Self.hintKey)
        showNews(wordsForListening)
    }

    // MARK: - The ear

    /// False if it could not be opened, and then hands-free is over.
    @discardableResult
    private func opensEar() -> Bool {
        if let problem = openMicrophone() {
            endHandsFree()
            cannotListen(problem)
            return false
        }
        followVoice()
        handsFree.earOpens()
        return true
    }

    private func closesEar() {
        guard handsFree.isEarOpen else { return }
        if press == nil { dictation.cancel() }
        handsFree.isEarOpen = false
    }

    /// Who wants to know how long nobody was heard.
    func followVoice() {
        dictation.onSound = isHandsFree ? { [handsFree] in handsFree.room = handsFree.room.hearing($0.decibels, until: $0.until) } : nil
        guard headStart.isOn || isHandsFree else { return dictation.onVoice = nil }
        dictation.onVoice = { [weak self] quiet in
            guard let self else { return }
            if headStart.isOn { headStart.voice(quietFor: quiet) }
            if isHandsFree { handsFree.turn = handsFree.turn.voice(quietFor: quiet, at: .now) }
        }
    }

    /// Never while Wisp itself talks, because it would hear that. In a task it is open as soon as the voice is quiet, and right after a question for a moment.
    private func mayListen(at now: HandsFree.Instant) -> Bool {
        guard press == nil, paused == nil, !speaker.isSpeaking, shortcuts.stage != .recording else { return false }
        switch phase {
        case .idle, .failed: return true
        case .listening: return false
        case .thinking, .speaking:
            if isActing { return true }
            guard phase == .thinking, let asked = handsFree.unanswered?.at else { return false }
            return handsFree.turn.isVoiceHeard && handsFree.isEarOpen || asked.duration(to: now) < handsFree.timing.secondThought
        }
    }

    // MARK: - What has to happen now

    private func looksAround(at now: HandsFree.Instant) {
        let state = handsFree
        if speaker.isSpeaking { (state.spokeAt, state.unanswered) = (now, nil) }
        if let press { return press.way == .handsFree ? looksAtTurn(at: now) : closesEar() }
        guard mayListen(at: now) else { return closesEar() }
        guard state.isEarOpen, dictation.isListening else {
            if let spokeAt = state.spokeAt, spokeAt.duration(to: now) < state.timing.echo { return }
            if state.spokeAt != nil || isActing { state.silentSince = now }  // it has answered, so all of the time is there again
            state.spokeAt = nil
            opensEar()
            return
        }
        if dictation.isReady { state.soundAt = now } else if state.soundAt.duration(to: now) > state.timing.gone { return endHandsFree(saying: Self.wordsForNoSound) }
        if isActing { state.silentSince = now }  // they look on
        // The words can be there before it is certain that somebody has said them.
        if !state.turn.text.isEmpty { hear(state.turn.text, isReleased: false) }
        guard press == nil else { return }
        // Whatever was left alone meanwhile changes nothing of that, or a room could keep it open for good.
        let silent = state.silentSince.duration(to: now) - state.timing.silence
        if silent > (state.room.isLoud(at: now, within: .seconds(1)) ? state.timing.lastWord : .zero) { return endHandsFree() }
        // Words that were for nobody here are forgotten, or they would stand in front of the next question.
        let isPast = state.turn.isOver(at: now, .init(tellsSettled: dictation.tellsSettled))
        if isPast || state.openedAt.duration(to: now) > state.timing.stretch && !state.turn.isVoiceHeard { opensEar() }
    }

    private func looksAtTurn(at now: HandsFree.Instant) {
        let state = handsFree
        if let begunAt = state.turn.begunAt, begunAt.duration(to: now) > state.timing.longest {
            state.endless += 1
            abandonListening()
            return state.endless < HandsFree.mostEndless ? closesEar() : endHandsFree(saying: Self.wordsForEndlessTalk)
        }
        let words = state.turn.text
        if state.known.words != words { state.known = (words, instant.isComplete(words, askedIn: frontPlace?.app) || HandsFreeWords.endsIt(words)) }
        let hint = SpokenTurn.Hint(isWhole: state.known.isWhole, isAsked: headStart.isAsked, tellsSettled: dictation.tellsSettled)
        guard state.turn.isOver(at: now, hint) else { return }
        let loudness = dictation.loudness
        finishListening()
        state.isEarOpen = false  // and what it heard is still being read
        state.unanswered = state.unanswered.map { ($0.text, now - state.timing.secondThought) }
        if !state.isFarAway(loudness) { state.learns(loudness) }
    }

    // MARK: - The words

    /// - Returns: Whether nobody else has to know of these words yet.
    func hearsHandsFree(_ soFar: String, isReleased: Bool) -> Bool {
        guard isHandsFree, !isReleased, press == nil || press?.way == .handsFree else { return false }
        handsFree.turn = handsFree.turn.hearing(soFar, at: .now)
        guard press == nil else { return false }
        // Two readings in a row have these words, or macOS has them. A sound, a word in passing or somebody far away disturbs nothing.
        // Until then nothing is asked early either, and no picture is taken.
        guard handsFree.isEarOpen, isSaid(soFar), knows(soFar) || HandsFreeWords.saySomething(soFar) && !handsFree.isFarAway(dictation.loudness) else { return true }
        if phase != .thinking || isActing { handsFree.unanswered = nil }  // that one has got its answer
        beginListening(by: .handsFree)
        return false
    }

    func settlesHandsFree() { if isHandsFree { handsFree.turn = handsFree.turn.settling() } }

    /// Whether somebody was heard saying it. A recognizer writes whole sentences out of a silent room.
    private func isSaid(_ words: String) -> Bool {
        let proof = SpokenProof(voice: handsFree.room.voice(since: handsFree.openedAt), certainty: dictation.certainty)
        let isKnownLanguage = !SpokenLanguage.isForeign(words, to: ownLanguages + handsFree.languages)
        let isEnough = proof.isEnough(for: words, isKnownLanguage: isKnownLanguage)
        if handsFree.judged != words {
            handsFree.judged = words
            Self.listeningLog.info("\(isEnough ? "Heard" : "Left alone", privacy: .public): \(proof.numbers(for: words), privacy: .public), \(isKnownLanguage ? "own" : "other", privacy: .public) language")
        }
        return isEnough
    }

    /// Numbers only, never a word of what was said in the room.
    private static let listeningLog = Logger(subsystem: "com.valen.wisp", category: "hands-free")

    /// The languages of the Mac, and the one that is listened for.
    private var ownLanguages: [Locale] { Locale.preferredLanguages.map(Locale.init(identifier:)) + [Locale.current, dictation.language].compactMap { $0 } }

    /// Something that Wisp does or answers by itself, so one word is enough.
    private func knows(_ words: String) -> Bool {
        if HandsFreeWords.endsIt(words) || instant.command(in: words, askedIn: frontPlace?.app) != nil { return true }
        if guide.isOn, GuideWords.wish(in: words) != nil { return true }
        return isTutoring && TutorWords.wish(in: words) != nil || drawings.handover.slip != nil && HandoverWords.scope(of: words, after: .offered) != nil
    }

    /// What to ask, or nil if nobody has said anything to Wisp after all.
    /// - Parameter live: What was heard while they talked.
    func wordsForHandsFree(_ final: String, after live: String) -> String? {
        let isKnown = knows(final)
        guard isSaid(final), isKnown || HandsFreeWords.saySomething(final) && HandsFreeWords.agree(live, final) else { return nil }
        (handsFree.endless, handsFree.silentSince) = (0, .now)
        // They have paused in the middle of a sentence, and the first half was on its way already.
        let words = isKnown ? final : [handsFree.unanswered?.text, final].compactMap { $0 }.joined(separator: " ")
        handsFree.unanswered = isKnown ? nil : (words, .now)
        return words
    }

    /// With the keys down, or typed: then it was meant, and so was its language.
    func notesLanguage(of question: String) {
        if !question.isEmpty, door.guest == nil { handsFree.learnsLanguage(of: question, own: SpokenLanguage.user(preferred: Locale.preferredLanguages, current: .current)) }
    }

    /// It was no question, so everything is as it was before.
    func leavesTheRoomAlone(_ press: Press) {
        if hasTaskWaiting { return leaveTaskAlone(saying: nil) }
        if paused != nil { return goOn() }
        phase = press.before
    }

    /// "Stop listening", "that's all". And "stop" alone, if there is nothing else to stop.
    func handsFreeAnswer(to sentence: Sentence) -> OwnAnswer? {
        guard isHandsFree, door.guest == nil else { return nil }
        let isNothingElse = !isBesideTask && !sentence.hasStoppedTask && !sentence.hasStoppedAnswer && !sentence.hasStoppedCommand && !drawings.motion.isMoving && !guide.isOn
        let isStop = isNothingElse && instant.command(in: sentence.text, isSpoken: sentence.isSpoken, askedIn: sentence.askedIn?.app)?.wish == .stop
        guard isStop || HandsFreeWords.endsIt(sentence.text) else { return nil }
        cancel()
        endHandsFree()
        return .done
    }

    // MARK: - The shortcut

    /// The keys go down, for whatever that turns out to be.
    func shortcutGoesDown() {
        handsFree.isThirdAwaited = handsFree.panelComes != nil
        handsFree.panelComes?.cancel()
        handsFree.panelComes = nil
        handsFree.wasListening = handsFree.isEarOpen
    }

    /// One tap while it listens ends it. One while it talks or thinks silences it, and it listens at once. A task goes on in any case.
    func tapInHandsFree() {
        guard !handsFree.wasListening, !isActing else { return endHandsFree() }
        cancel()
        (handsFree.spokeAt, handsFree.silentSince) = (nil, .now)
    }

    /// Two quick taps open the panel, because the icon in the menu bar can be hidden. A third one may still come, and the panel is not to flash up for that.
    func opensPanelSoon() {
        handsFree.panelComes?.cancel()
        // A single modifier is only known to be held after a moment, because it is typed with as well.
        let wait = TapsInARow.wait(lag: shortcuts.shortcut.isLone ? ChordState.loneWait : .zero)
        handsFree.panelComes = Task { [weak self] in
            // Sleeping only fails when there was a third tap, or a hold.
            do {
                let end = ContinuousClock.now + wait
                try await Task.sleep(until: end, clock: .continuous)
                // Everything was held up, the keys as well, and they may have gone down long ago.
                if end + Self.heldUp < .now { try await Task.sleep(for: Self.heldUp) }
            } catch { return }
            guard !Task.isCancelled, let self else { return }
            handsFree.panelComes = nil
            shortcuts.tapIsSpent()  // whoever taps once more now is late, and that begins nothing
            onDoublePress?()
        }
    }
}
