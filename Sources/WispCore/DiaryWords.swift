import Foundation

/// What a question in the list says about how it went.
public extension DiaryEntry {
    /// Nil for an answer that only talked and was heard to its end: there is nothing to say about that.
    var outcome: String? {
        let (ending, done) = (visibleEnding, steps.count { $0.state == .done })
        guard ending != .answered else { return steps.isEmpty ? nil : done == 0 ? "Nothing was done" : Self.steps(done) }
        return [endingWords, done == 0 ? nil : "\(Self.steps(done)) done"].compactMap { $0 }.joined(separator: ", ")
    }

    /// Claude can be done without having said or done anything, and an answer can be taken back.
    var visibleEnding: Ending { ending == .answered && answer == nil && steps.isEmpty ? .brokeOff : ending }

    private var endingWords: String {
        switch visibleEnding {
        case .answered: ""
        case .interrupted: answer == nil ? "Stopped" : "Interrupted"
        case .stopped: "Stopped"
        case .declined: "You said no"
        case .unanswered: "You didn’t answer"
        case .brokeOff: answer == nil ? "No answer came" : "Broke off"
        case .nothingDone: "Nothing was done"
        case .didNotWork: "It didn’t work"
        case .tookTooLong: "Took too long"
        case .inUse: "You were using the window"
        }
    }

    private static func steps(_ count: Int) -> String {
        count == 1 ? "1 step" : "\(count) \(count < mostSteps ? "" : "or more ")steps"
    }

    /// Why a step is not done. Nil when it is.
    func fate(of step: Step) -> String? {
        switch step.state {
        case .done: nil
        case .failed: "didn’t work"
        case .refused: ending == .unanswered ? "no answer" : "you said no"
        case .cutOff: "cut off"
        }
    }

    /// The day and the time, in English like everything around it.
    func stamp(timeZone: TimeZone = .current) -> String {
        date.formatted(Date.FormatStyle(date: .long, time: .shortened, locale: Locale(identifier: "en_US"), timeZone: timeZone))
    }

    /// All of it as plain text, to be pasted somewhere else.
    func log(timeZone: TimeZone = .current) -> String {
        let list = steps.enumerated().map { "\($0 + 1). \($1.sentence)" + (fate(of: $1).map { " (\($0))" } ?? "") }
        let end = [list.joined(separator: "\n"), outcome ?? ""].filter { !$0.isEmpty }.joined(separator: "\n")
        return ["\(question)\n\(stamp(timeZone: timeZone))", answer ?? "", end].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}

public extension DiaryEntry.Step {
    /// With a capital letter and real quotation marks. Names from the screen have none of their own, see `TaskTrace`.
    var sentence: String {
        let parts = words.components(separatedBy: "\"").enumerated().map { ($0 == 0 ? "" : $0.isMultiple(of: 2) ? "”" : "“") + $1 }
        let text = parts.joined()
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}
