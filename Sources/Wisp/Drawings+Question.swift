import CoreGraphics

/// What a question has to do with the boards that are open. Asking changes nothing, so it is also asked for a question that may never go out.
extension Drawings {
    struct Subject {
        /// The board that the question is most likely about.
        var board: OpenBoard?
        /// The boards that stay once the answer begins. With drawing off, nobody could clear the others.
        var staying: [OpenBoard]
        /// Whether anything says that it is about this board, and it is not only the newest one.
        var isAbout = true
        /// The step at which the person left the movement on it.
        var leftAt: Int?

        /// The board as text, and the names of the others.
        var note: String? { board.map { TextNote.note(for: $0, among: staying, isAbout: isAbout, leftAt: leftAt) } }
    }

    /// The newest of these is what the person has seen last of their own answers. What was drawn for a guest since then has to be named or pointed at.
    private var ownBoardsLast: [OpenBoard] { boards.filter(isOfGuest) + boards.filter { !isOfGuest($0) } }

    /// - Parameter circled: The boards that were circled while asking. The last one is what the question is about.
    func subject(of question: String, isDrawing: Bool, circled: [OpenBoard.ID] = []) -> Subject {
        let pointer = pointer(), boards = ownBoardsLast
        let place = BoardQuestion.subject(
            of: question, among: boards.map(\.board), underPointer: isPointerOnPanel ? nil : boards.lastIndex { $0.frame.contains(pointer) }
        )
        let asked = boards.last { $0.id == circled.last } ?? place.map { boards[$0] } ?? broughtBack
        let sheets = asked.map { ContinuedText.sheets(of: $0, among: boards).map(\.id) } ?? []
        let staying = isDrawing ? boards : boards.filter { $0.isPinned || sheets.contains($0.id) || circled.contains($0.id) }
        let isAbout = asked != nil || staying.last.map { wasJustWritten($0) || $0.frame.contains(pointer) } ?? false
        let board = asked ?? staying.last
        return Subject(board: board, staying: staying, isAbout: isAbout, leftAt: board.flatMap { motion.player(for: $0.id)?.leftAt })
    }
}
