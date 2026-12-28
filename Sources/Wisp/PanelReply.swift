import SwiftUI
import WispCanvas

/// The last answer under its question, and what Forget conversation took away with it, which stands in the same place.
struct ConversationSection: View {
    @ObservedObject var state: AppState
    @ObservedObject private var shelf: BoardShelf
    @ObservedObject private var diary: Diary

    init(state: AppState) {
        self.state = state
        (shelf, diary) = (state.shelf, state.diary)
    }

    var body: some View {
        let forgotten = ForgottenBoards(shelf, diary)
        if state.hasMemory || forgotten != nil {
            VStack(alignment: .leading, spacing: 6) {
                if state.hasMemory { conversation }
                if let forgotten { ForgottenRow(summary: forgotten.summary, onUndo: undo) }
            }
        }
    }

    @ViewBuilder private var conversation: some View {
        if !state.lastReply.isEmpty {
            head
            AnswerText(answer: state.lastReply)
        }
        lastLine
    }

    /// The question, and beside it what can be done with the answer. One with a password in it stands nowhere.
    private var head: some View {
        HStack(alignment: .top, spacing: 8) {
            if state.lastQuestion.isEmpty { Text("Last answer").panelCaption() } else { AskedQuestion(words: state.lastQuestion) }
            Spacer(minLength: 0)
            LastAnswerButtons(state: state)
        }
    }

    private func undo() {
        shelf.undoForgetting()
        diary.undoForgetting()
    }

    private var lastLine: some View {
        HStack(alignment: .firstTextBaseline) {
            if state.lastReply.isEmpty { Text("No answer yet").panelCaption() } else { CostLine(record: state.ownRecord) }
            Spacer(minLength: 8)
            ForgetButton(shelf: shelf, diary: diary, onForget: state.clearHistory)
        }
    }
}

/// An answer. A long one scrolls: it is cut through the middle of a line and fades out, and an arrow leads on.
struct AnswerText: View {
    enum Cut {
        /// Of a line in `Theme.bodyFont`.
        static let lineHeight: CGFloat = 16
        static let height = lineHeight * 10.5
        /// How far the arrow goes. The last full line stays in sight.
        static let page = lineHeight * 8

        /// An answer that only just does not fit gets the half line more instead of an arrow.
        static func height(for text: CGFloat) -> CGFloat { text <= height + lineHeight / 2 ? text : height }

        /// The page to go to next, when the text has been scrolled up by `offset`.
        static func nextPage(after offset: CGFloat) -> Int { Int((max(offset, 0) + lineHeight) / page) + 1 }
    }

    let answer: String
    @State private var height: CGFloat = 0

    var body: some View {
        InkScroll(name: "reply", step: Cut.page, next: { offset, _ in Cut.nextPage(after: offset) }) {
            Text(answer)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
        }
        // A new answer gets a scroll view of its own, which starts at its first line. The height stays until it is measured.
        .id(answer)
        // A scroll view has no height of its own, so it follows the text up to a limit.
        .frame(height: Cut.height(for: height))
    }
}
