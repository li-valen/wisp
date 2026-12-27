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

    /// - Parameter typed: What Wisp typed for it. Where the answer or the name of a step repeats that, only its length stays.
    public init(id: UUID = UUID(), date: Date, question: String, answer: String?, steps: [Step], ending: Ending, typed: [String] = []) {
        self.id = id
        // As exact as the file has it, so that what is read back is equal.
        self.date = Date(timeIntervalSince1970: date.timeIntervalSince1970)
        self.question = question
        self.answer = answer.map { TypedText.hidden(in: $0, typed) }
        self.steps = steps.map { Step(words: TypedText.hidden(in: $0.words, typed), state: $0.state) }
        self.ending = ending
    }

    func answered(_ answer: String?) -> DiaryEntry {
        DiaryEntry(id: id, date: date, question: question, answer: answer, steps: steps, ending: ending)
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

/// What Wisp typed can be a letter or a code. It is named by its length wherever something else quotes it.
public enum TypedText {
    /// Shorter ones are in every other word.
    private static let shortest = 3

    public static func hidden(in text: String, _ typed: [String]) -> String {
        typed.filter { $0.count >= shortest }.sorted { $0.count > $1.count }
            .reduce(text) { $0.replacingOccurrences(of: $1, with: "[\($1.count) characters]") }
    }
}
