import Combine
import WispCore

/// Holds back the later rungs of an answer until the person asks for them.
///
/// The words that may be told now pass through. The rest stays in `ladder`, which nothing else reads: neither the last answer
/// nor a board, a log or VoiceOver gets to see it.
@MainActor
final class Tutor: ObservableObject {
    /// What was written in the last answer and not told yet. It is there once that answer has arrived or was cut off.
    @Published private(set) var ladder: HintLadder?

    /// The answer that is arriving.
    private enum Arrival {
        /// Everything passes, and a stray `@hold` is dropped.
        case open
        /// The first rung is told as it comes. Whether there was anything of it yet.
        case first(hasBegun: Bool)
        case later(HintLadder)
    }

    private var arrival = Arrival.open
    private var splitter = HoldSplitter()

    /// How many rungs can be asked for. While this is not 0, the ladder is open.
    var rungsLeft: Int { ladder?.left ?? 0 }

    // MARK: - One answer

    /// What Claude has to know before the next question, if anything.
    func note(isOn: Bool) -> String? { TutorNote.text(isOn: isOn, before: ladder) }

    /// Starts the answer to a question for Claude, which closes the old ladder. Returns the note that goes with the question.
    func begin(isOn: Bool) -> String? {
        let note = note(isOn: isOn)
        close()
        arrival = isOn ? .first(hasBegun: false) : .open
        return note
    }

    /// Takes the next piece of the answer and returns the part of it that is for now.
    func words(in piece: String) -> String {
        let (next, pieces) = splitter.appending(piece)
        splitter = next
        return pieces.map(told).joined()
    }

    /// The answer is complete. Returns the last words that are for now.
    func finish() -> String {
        let rest = splitter.finish().map(told).joined()
        settle { $0.arrived() }
        return rest
    }

    /// The answer was stopped. Does nothing once it is complete.
    func cut() { settle { $0.cut() } }

    /// Forgets what was held back.
    func close() {
        (arrival, splitter) = (.open, HoldSplitter())
        if ladder != nil { ladder = nil }
    }

    private func settle(_ end: (HintLadder) -> HintLadder) {
        if case let .later(rungs) = arrival {
            let ended = end(rungs)
            ladder = ended.hasUnheard ? ended : nil
        }
        (arrival, splitter) = (.open, HoldSplitter())
    }

    private func told(_ piece: HoldPiece) -> String {
        switch (arrival, piece) {
        case let (.open, .text(text)): return text
        case (.open, .hold), (.first(hasBegun: false), .hold): return ""
        case let (.first(hasBegun), .text(text)):
            arrival = .first(hasBegun: hasBegun || !text.allSatisfy(\.isWhitespace))
            return text
        case (.first, .hold):
            arrival = .later(HintLadder())
            return "\n"  // so that its last sentence does not wait for more
        case let (.later(ladder), .text(text)):
            arrival = .later(ladder.adding(text))
            return ""
        case let (.later(ladder), .hold):
            arrival = .later(ladder.endingRung())
            return ""
        }
    }

    // MARK: - When more is asked for

    /// The next rung, or all that is left. From now on they count as heard.
    func take(all: Bool) -> [String] {
        guard let ladder else { return [] }
        let (rest, rungs) = all ? ladder.rest() : ladder.next().map { ($0, [$1]) } ?? (ladder, [])
        self.ladder = rest.hasUnheard ? rest : nil
        return rungs
    }
}
