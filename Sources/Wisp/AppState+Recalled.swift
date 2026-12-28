import Foundation
import WispCanvas
import WispCore

/// Since when things on the shelf belong to a conversation from before Wisp was started again.
struct RecalledTalk {
    let began: Date
    /// When the last question was asked that got an answer. Nil once there is a newer one.
    var last: Date?
}

/// The panel shows the last question and its answer again, but the text that they are about is closed. It is still what "make it shorter" and "copy
/// that" mean, so Claude gets it with the first question, and it opens as soon as something is done with it.
extension AppState {
    func recallBoards(of talk: [DiaryEntry]) {
        recalled = talk.first.map { RecalledTalk(began: $0.date, last: talk.last { $0.answer != nil }?.date) }
    }

    /// Whether this was drawn in the conversation, and is closed because Wisp was quit.
    func isFromRecalledTalk(_ entry: ShelfEntry) -> Bool { recalled.map { entry.date >= $0.began } ?? false }

    /// The first sheet of the text that the last answer wrote, as long as it is closed. A board that was drawn for a guest is no newer one of theirs.
    var recalledText: ShelfEntry? { drawings.boards.allSatisfy(drawings.isOfGuest) ? textFromBefore : nil }

    private var textFromBefore: ShelfEntry? {
        guard let last = recalled?.last, let text = shelf.entries.first(where: { $0.isText && $0.date >= last }) else { return nil }
        return ContinuedText.sheets(of: text, among: shelf.entries).first
    }

    /// The text that the last answer wrote, if it is open. After a restart that is the one from before, once it was opened.
    var writtenText: OpenBoard? {
        drawings.ownText ?? textFromBefore.flatMap { text in drawings.boards.first { $0.id == text.id } }
    }

    /// Whether "it" can be a text of Wisp's.
    var mayMeanText: Bool { drawings.shownText != nil || recalledText != nil }

    /// The closed text as draw lines. A long one only goes along when the question seems to be about it: nobody can point at it.
    func recalledNote(for question: String) -> String? {
        guard door.guest == nil, let text = recalledText else { return nil }
        let whole = ContinuedText.whole(ContinuedText.sheets(of: text, among: shelf.entries))
        guard TextNote.isShort(whole) || BoardQuestion.subject(of: question, among: [whole]) != nil else { return nil }
        return BoardText.note(for: whole, opening: BoardText.closed)
    }

    /// Opens it for the first line that changes it, if Claude knows of it.
    func expectChange(isTold: Bool) {
        drawings.that.closed = nil
        guard isTold, let text = recalledText else { return }
        drawings.that.closed = ClosedText(title: text.board.title) { [weak self] in self?.openRecalled(text) }
    }

    /// All sheets of it. Returns the first.
    @discardableResult
    func openRecalled(_ text: ShelfEntry) -> OpenBoard? {
        guard reopen(text) else { return nil }
        return drawings.boards.first { $0.id == text.id }
    }
}
