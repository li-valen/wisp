import Combine
import WispCore

/// Guides the person, one guide at a time, as `Tutor` has one ladder. There is none yet: this is where everything else meets it.
@MainActor
final class GuideDesk: ObservableObject {
    /// Nil as long as nobody is guided.
    @Published private(set) var course: GuideCourse?
    private var splitter = GuideSplitter()

    /// Claude begins to write. What was left of the reply before is of no use.
    func replyBegins() { splitter = GuideSplitter() }

    /// Takes the next piece of a reply and returns it without the lines of a guide. Whatever is left is drawn, spoken and carried out.
    func words(in piece: String) -> String {
        let (next, pieces) = splitter.appending(piece)
        splitter = next
        return pieces.map(taken).joined()
    }

    /// The same for what was held back at the end of a reply.
    func lastWords() -> String {
        defer { splitter = GuideSplitter() }
        return splitter.finish().map(taken).joined()
    }

    private func taken(_ piece: GuidePiece) -> String {
        switch piece {
        case let .text(words): return words
        case let .line(line):
            course = course?.taking(line)
            return ""
        }
    }

    /// Whether it would take these words, or could with more of them. Only while a guide goes on. When in doubt yes.
    func mayMean(_ soFar: String) -> Bool { false }
}
