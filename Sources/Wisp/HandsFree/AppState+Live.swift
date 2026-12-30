import Foundation
import WispCore
import WispHandsCore

/// Doing things while they are still being said, without a key in the hand and with nothing else going on. A command is done as soon as it is certain where it
/// ends (`LiveCommands`), one after the other. A whole request goes to Claude as soon as its words rest, and whoever goes on then changes it before anything was
/// done: the hands wait until the sentence is over by the old measure, and nothing is said while they talk.
extension AppState {
    /// Call it with every text and once more when it has settled.
    func doesWhatWasSaid(_ text: String, isSettled: Bool) {
        guard press?.way == .handsFree, !isActing, paused == nil, door.guest == nil else { return }
        let live = handsFree
        if HandsFreeWords.takesBack(live.live.rest(of: text)) { live.deeds?.cancel() }
        while let next = live.live.next(in: text, isAtRest: isSettled && !live.turn.isVoiceHeard, wish: { [instant] in instant.command(in: $0)?.wish }) {
            let sentence = Sentence(text: next.words, pointer: drawings.isPointerOnPanel ? nil : camera.pointer(), isSpoken: true, askedIn: frontPlace)
            guard let command = instant.command(in: next.words), !isAboutSomethingElse(command.wish, sentence) else { return }
            live.live = next.after
            does(command, for: sentence)
        }
    }

    /// In the order in which they were said.
    private func does(_ command: InstantHands.Command, for sentence: Sentence) {
        let before = handsFree.deeds
        handsFree.silentSince = .now
        onCommand?()
        instant.remember(command)
        handsFree.deeds = Task { [weak self] in
            await before?.value
            guard !Task.isCancelled, let self else { return }
            if case let .open(wish) = command.wish, wish.isBoard { return openBoard(called: wish.name) }
            do { if let news = try await carryOut(command, for: sentence) { showNews(news.words) } } catch is CancellationError {} catch { showNews(error.localizedDescription) }
        }
    }

    // MARK: - A request that has only just gone out

    /// Whether these words are a whole request, so that Claude can have them although they may go on. Not often in one sentence: each costs a question.
    func isWholeRequest(_ words: String) -> Bool {
        handsFree.cuts < HandsFree.mostCuts && HandsFreeWords.count(in: words) >= HandsFree.wholeFrom && !HandsFreeWords.goOn(words) && QuestionPurpose(of: words) != .unclear
    }

    /// Every look around: the hands go on once that is over, and a voice that would begin while somebody still talks waits.
    func followsDoubt(at now: HandsFree.Instant) {
        if handsFree.certainAt != nil {
            if !mayStillGoOn { handsFree.certainAt = nil }
            talkChanged()
        }
        let beginsNow = speaker.isSpeaking && handsFree.spokeAt == nil && handsFree.isEarOpen
        if beginsNow, handsFree.room.isLoud(at: now, within: .milliseconds(300)) { somebodyTalksOver(since: now - .milliseconds(500)) }
    }

    /// The hands wait for that long after a request that went out early: until then it may still become another one.
    var mayStillGoOn: Bool {
        guard let end = handsFree.certainAt else { return false }
        return .now < end || handsFree.room.isLoud(at: .now, within: .milliseconds(300)) && .now < end + HandsFree.longestDoubt
    }
}
