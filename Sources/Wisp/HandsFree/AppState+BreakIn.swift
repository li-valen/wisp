import Foundation
import WispCore

/// Talking over Wisp. `OwnVoice` takes its own voice out of the sound and says when somebody else begins. Wisp only falls silent then, and does nothing else. If
/// words follow that somebody has said, they go the same way as with the keys held in the middle of an answer. If none do, it goes on where it was.
extension AppState {
    /// From the third tap on, or with the first word of a question that follows two taps.
    func keepsMicrophoneOpen() {
        dictation.staysOpen(without: speaker.natural?.played) { [weak self] in self?.somebodyTalksOver(since: $0) }
        dictation.onEverySound = { [weak self] in self?.listensForStop($0) }
    }

    /// While its own voice sounds. What the voice of macOS plays nobody gets to know, so the microphone is off for that.
    func followOwnVoice() {
        guard speaker.isSpeaking, handsFree.breakIn == nil, press == nil, paused == nil else { return dictation.ownVoice?.isQuiet() ?? () }
        if speaker.isHeardFromMac || !dictation.hearsOverVoice || handsFree.isDeaf { return dictation.shuts() }
        dictation.ownVoice?.talks(isAloud: !speaker.isWritten)
    }

    func somebodyTalksOver(since start: HandsFree.Instant) {
        guard isHandsFree, speaker.isSpeaking, press == nil, paused == nil, handsFree.breakIn == nil else { return }
        // In a task it talks on until it is certain that this was for Wisp, or every noise would hold that up.
        if !isActing { speaker.pause() }
        handsFree.breakIn = .init(at: .now, words: speaker.wordsAround, isSilent: !isActing)
        opensEar(from: start - HandsFree.lead)
        tellBoard()
    }

    /// Nobody has said anything after all, or not to Wisp.
    /// - Returns: Whether that was the case just now.
    func endsBreakIn(at now: HandsFree.Instant) -> Bool {
        guard let breakIn = handsFree.breakIn, press == nil else { return false }
        let isLong = breakIn.at.duration(to: now) > handsFree.timing.longestBreak
        guard isLong || breakIn.at.duration(to: now) > handsFree.timing.wordless && !handsFree.room.isLoud(at: now, within: handsFree.timing.wordless) else { return false }
        closesEar()
        talksOn()
        handsFree.mistakes += 1
        dictation.ownVoice?.wasMistaken()
        return true
    }

    func talksOn() {
        if handsFree.breakIn?.isSilent == true { speaker.resume() }
        handsFree.breakIn = nil
    }

    /// From here on it is as with the keys: a command such as "louder" is done beside the answer, and everything else ends it.
    func takesOverFromVoice() {
        handsFree.breakIn = nil
        takeOver()
    }

    /// The last of its own words can still be in the sound. Whoever says just these has to say them once it is quiet.
    func isOwnEcho(_ words: String) -> Bool {
        guard let breakIn = handsFree.breakIn ?? handsFree.lastBreakIn, OwnWords.isPart(words, of: breakIn.words) else { return false }
        return !breakIn.isSilent || handsFree.room.voice(since: breakIn.at + HandsFree.fades).length < HandsFree.clearly
    }

    // MARK: - The slip

    /// The sound that says so comes with the microphone, which takes a second with a wireless headset: whoever waits for it loses no word.
    func saysThatItHears() {
        guard !handsFree.hasGreeted, dictation.isReady || press != nil else { return }
        handsFree.hasGreeted = true
        cues.play(.listen)
    }

    func tellBoard() {
        guard isHandsFree else { return handsFree.board.show(nil) }
        handsFree.board.show(ListeningNews(stage: listeningStage, words: press?.way == .handsFree ? handsFree.turn.text : ""))
        handsFree.board.hears(dictation.level)
        handsFree.window?.pointerMoved(to: drawings.pointer())
    }

    private var listeningStage: ListeningNews.Stage {
        if speaker.isSpeaking, handsFree.breakIn == nil, press == nil, paused == nil { return .talking(isHeard: dictation.hearsOverVoice) }
        guard dictation.isOpen, dictation.isReady || handsFree.hasGreeted else { return .opening }
        if press != nil { return .listening }
        return isActing ? .working : phase == .thinking ? .thinking : .listening
    }
}
