import SwiftUI
import WispHandsCore

/// The commands that a yes would run, as code looks on a board of text.
struct CommandCard: View {
    private static let font = Font.system(size: 12, design: .monospaced)
    private static let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)

    let command: String
    var more = 0

    var body: some View {
        // Farther apart than the lines of one, or a long one would look like two.
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(command.split(separator: "\n").enumerated()), id: \.offset) { _, line in
                Text(verbatim: Self.unbroken(String(line))).font(Self.font).fixedSize(horizontal: false, vertical: true)
            }
            if more > 0 { Text(verbatim: "and \(more) more").font(Theme.captionFont).foregroundStyle(Theme.ink.softInk.color) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Theme.ink.card.color, in: Self.shape)
        .overlay { Self.shape.strokeBorder(Theme.ink.hairline.color, lineWidth: 1) }
        // Under the words, beside the column with the dot.
        .padding(.leading, MarkColumn.width + MarkColumn.gap)
    }

    /// "…" alone in a line says nothing.
    private static func unbroken(_ line: String) -> String {
        line.replacingOccurrences(of: " …", with: "\u{A0}…").replacingOccurrences(of: "… ", with: "…\u{A0}")
    }
}

extension RiskQuestionView {
    init(_ question: RiskQuestion, onShow: (() -> Void)? = nil, onAnswer: @escaping (Bool) -> Void) {
        self.init(
            text: Self.unbroken(question.words), command: question.note.command, more: question.note.moreCommands, onShow: onShow, onAnswer: onAnswer
        )
    }

    /// The last two words belong together: "ahead?" alone in a line says nothing.
    private static func unbroken(_ text: String) -> String { text.replacingOccurrences(of: "Go ahead?", with: "Go\u{A0}ahead?") }
}
