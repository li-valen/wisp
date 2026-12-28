import SwiftUI
import WispCanvas

/// The last answer, if there was one, and a way to forget everything that was asked.
struct ConversationSection: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(state.lastReply.isEmpty ? "No answer yet" : "Last answer").panelCaption()
                Spacer()
                Button("Forget conversation", action: state.clearHistory)
                    .buttonStyle(.plain)
                    .font(Theme.captionFont)
                    .underline()
            }
            ForgetWarning(shelf: state.shelf, diary: state.diary)
            if !state.lastReply.isEmpty {
                AskedQuestion(words: state.lastQuestion)
                AnswerText(answer: state.lastReply)
                CostLine(record: state.record)
            }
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
