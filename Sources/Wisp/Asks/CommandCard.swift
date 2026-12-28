import SwiftUI
import WispHandsCore

/// The command that a yes would run, as code looks on a board of text.
struct CommandCard: View {
    private static let font = Font.system(size: 12, design: .monospaced)
    private static let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)

    let command: String

    var body: some View {
        Text(verbatim: command)
            .font(Self.font)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Theme.ink.card.color, in: Self.shape)
            .overlay { Self.shape.strokeBorder(Theme.ink.hairline.color, lineWidth: 1) }
            // Under the words, beside the column with the dot.
            .padding(.leading, MarkColumn.width + MarkColumn.gap)
    }
}

extension RiskQuestionView {
    init(_ question: RiskQuestion, onAnswer: @escaping (Bool) -> Void) {
        self.init(text: Self.unbroken(question.words), command: question.note.command, onAnswer: onAnswer)
    }

    /// The last two words belong together: "ahead?" alone in a line says nothing.
    private static func unbroken(_ text: String) -> String { text.replacingOccurrences(of: "Go ahead?", with: "Go\u{A0}ahead?") }
}
