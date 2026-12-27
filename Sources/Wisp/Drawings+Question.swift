import CoreGraphics

/// What a question has to do with the boards that are open. Asking changes nothing, so it is also asked for a question that may never go out.
extension Drawings {
    struct Subject {
        /// The board that the question is most likely about.
        var board: OpenBoard?
        /// The boards that stay once the answer begins. With drawing off, nobody could clear the others.
        var staying: [OpenBoard]

        /// The board as text, and the names of the others.
        var note: String? {
            board.map { board in
                BoardText.note(for: board.board, besides: staying.filter { $0.id != board.id }.map(\.board.title)) + ContinuedTitle.note(besides: board, among: staying)
            }
        }
    }

    /// - Parameter circled: The boards that were circled while asking. The last one is what the question is about.
    func subject(of question: String, isDrawing: Bool, circled: [OpenBoard.ID] = []) -> Subject {
        let pointer = pointer()
        let place = BoardQuestion.subject(
            of: question, among: boards.map(\.board), underPointer: boards.lastIndex { $0.frame.contains(pointer) }
        )
        let asked = boards.last { $0.id == circled.last } ?? place.map { boards[$0] }
        let staying = isDrawing ? boards : boards.filter { $0.isPinned || $0.id == asked?.id || circled.contains($0.id) }
        return Subject(board: asked ?? staying.last, staying: staying)
    }
}
