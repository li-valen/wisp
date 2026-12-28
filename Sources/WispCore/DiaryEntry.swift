import Foundation

/// One question that went to Claude, with what was heard of the answer, what Wisp did and how it ended.
///
/// It holds no picture, and of a text that Wisp typed only the length.
public struct DiaryEntry: Codable, Equatable, Sendable, Identifiable {
    public enum Ending: String, Codable, Sendable, CaseIterable {
        /// Claude was done.
        case answered
        /// The person went on while Wisp was still answering.
        case interrupted
        /// The person stopped a task.
        case stopped
        /// They said no to a risky step.
        case declined
        /// They did not say anything when Wisp asked about one.
        case unanswered
        /// The connection was lost, or something else went wrong.
        case brokeOff
        case nothingDone, didNotWork, tookTooLong
        /// They kept using the window that the task worked in.
        case inUse
    }

    public struct Step: Codable, Equatable, Sendable {
        public enum State: String, Codable, Sendable { case done, failed, refused, cutOff }

        /// As Claude is told about it: `click "Save"`.
        public let words: String
        public let state: State

        public init(words: String, state: State) { (self.words, self.state) = (words, state) }
    }

    /// Of a longer task the last ones are kept, as in `TaskTrace`.
    public static let mostSteps = 20

    public let id: UUID
    /// When it went out.
    public let date: Date
    public let question: String
    /// Nil when nothing of an answer was heard.
    public let answer: String?
    public let steps: [Step]
    public let ending: Ending
    /// The boards that it drew and that go with the conversation, see `BoardShelf`.
    public let boards: [UUID]

    /// - Parameter typed: What Wisp typed. Where the answer or the name of a step repeats that, only its length stays.
    public init(
        id: UUID = UUID(), date: Date, question: String, answer: String?, steps: [Step], ending: Ending, boards: [UUID] = [], typed: TypedText = TypedText()
    ) {
        self.id = id
        // As exact as the file has it, so that what is read back is equal.
        self.date = Date(timeIntervalSince1970: date.timeIntervalSince1970)
        self.question = question
        self.answer = answer.map(typed.hidden)
        self.steps = steps.map { Step(words: typed.hiddenInNames(of: $0.words), state: $0.state) }
        self.ending = ending
        self.boards = boards
    }

    func answered(_ answer: String?) -> DiaryEntry {
        DiaryEntry(id: id, date: date, question: question, answer: answer, steps: steps, ending: ending, boards: boards)
    }

    func with(boards: [UUID]) -> DiaryEntry {
        DiaryEntry(id: id, date: date, question: question, answer: answer, steps: steps, ending: ending, boards: boards)
    }

    /// What the conversation has of it. Nil without an answer.
    public var exchange: Exchange? { answer.map { Exchange(user: question, assistant: $0) } }

    /// Whether every word of a search is in the question, the answer or the steps. An empty search finds everything.
    public func matches(_ search: String) -> Bool {
        let words = search.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return true }
        let text = ([question, answer ?? ""] + steps.map(\.words)).joined(separator: "\n")
        return words.allSatisfy(text.localizedStandardContains)
    }
}
