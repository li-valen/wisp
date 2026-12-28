import Foundation

/// How a task ended. The panel has all of it at once. Beside the companion it hangs once the voice and the marks are done: before that it would tell what nobody
/// has heard yet, and the next mark would wipe it.
struct EndNote: Equatable {
    /// What Wisp or Claude said at the end.
    let words: String
    /// What is not said: where something is that was opened, or that the clipboard has something else now.
    let place: String?
    /// Whether the words are only now said or written there. What somebody has just heard does not hang over their page as well.
    let isTold: Bool

    var whole: String { [words, place].compactMap { $0 }.joined(separator: " ") }
    /// Nothing that is there already.
    var beside: String? { isTold ? place : whole }
}

extension AppState {
    /// All of a task is done, and its last words may still have to be said.
    /// - Parameters:
    ///   - last: What was said at the end. Nil if Claude had nothing to add, and then what it said last can be long ago.
    ///   - earlier: That.
    func showEnd(_ last: String?, after earlier: String, at place: String?) {
        let words = last ?? earlier
        // As long as the voice has something to say, these are what it says last.
        let end = EndNote(words: words, place: place, isTold: last != nil || speaker.isSpeaking || speaker.shows(words))
        endNote = end
        notice = end.whole
    }

    /// Nothing is left to say or to draw. If something else was shown since, that stays.
    func endWasHeard() {
        guard let end = endNote else { return }
        endNote = nil
        if notice == end.whole, let words = end.beside { endNotes.send(CompanionNote(words: words)) }
    }

    /// What of a notice hangs beside the companion. What stands on a written slip already is not shown twice, and how a task ended has to wait.
    func besideCompanion(_ notice: String) -> CompanionNote? {
        guard endNote?.whole != notice, !speaker.shows(notice) else { return nil }
        return CompanionNote(words: notice, stays: isWaitNoticeShown)
    }
}
