import Foundation
import WispCore

/// "Copy a report": what somebody needs to find out why Wisp did not work. Everything in it is a number, a setting or a name that Wisp
/// itself has for something. No question, no answer, no key, no name from the screen, and no message that came from elsewhere.
struct Report {
    /// How Wisp is set up, line by line: "Microphone" and "on".
    let setup: [(name: String, value: String)]
    let times: StepTimes?
    let looks: [AnswerRecord.Look]
    /// The model that was too busy, if another one was asked in its place.
    let chosen: ClaudeModel?
    let end: String?
    let trouble: Trouble?
    let date: Date

    /// What the button copies.
    static let contents = "Versions, permissions, the connection, the last problem and how long each step took. Nothing of what you said or what was on the screen."

    private static let locale = Locale(identifier: "en_US")

    var text: String {
        let parts = [
            ["Wisp report, \(Self.day(date)). Nothing that was said, typed or seen is in it."], Self.columns(setup), steps, answers,
            [trouble.map { "Last problem: \($0.name), \(Self.day($0.date))" } ?? "No problem since Wisp was opened."],
        ]
        return parts.filter { !$0.isEmpty }.map { $0.joined(separator: "\n") }.joined(separator: "\n\n") + "\n"
    }

    private var steps: [String] {
        guard let times else { return ["Nothing was asked since Wisp was opened."] }
        let start = times.isSpoken ? "after letting go of the keys" : "after Return or a click"
        let early = looks.first?.meter.isEarly == true ? ", asked while they were down" : ""
        let rows = Milestone.inOrder.compactMap { step in times.reached[step].map { (step.reportName, Self.seconds($0)) } }
        return ["Last question, \(start)\(early):" + (rows.isEmpty ? " no steps." : "")] + Self.columns(rows)
    }

    private var answers: [String] {
        guard let first = looks.first else { return times == nil ? [] : ["Claude was not asked."] }
        let start = times?.start ?? first.askedAt
        let rows = looks.enumerated().map { index, look in
            let tokens = look.meter.count
            let counts = "read \(Self.number(tokens.read)), \(Self.number(tokens.kept)) of it kept from before, wrote \(Self.number(tokens.written))\(tokens.isWhole ? "" : " or more")"
            return ("Look \(index + 1)", "\(Self.seconds(start.duration(to: look.askedAt))), \(tokens.total > 0 ? counts : "nothing counted")")
        }
        // Without a first word there was no answer, whoever was asked.
        let asked = (times?.reached[.firstText] == nil ? "Asked " : "Answered by ") + (first.meter.provider.map { "a model through \($0)" } ?? first.model.rawValue)
        let reason = chosen.map { ", because \($0.rawValue) was too busy" } ?? ""
        return [asked + reason + ":"] + Self.columns(rows + (end.map { [("Ended", $0)] } ?? []))
    }

    // MARK: - Writing

    private static func columns(_ rows: [(name: String, value: String)]) -> [String] {
        let width = (rows.map(\.name.count).max() ?? 0) + 2
        return rows.map { $0.name.padding(toLength: width, withPad: " ", startingAt: 0) + $0.value }
    }

    private static func seconds(_ duration: Duration) -> String {
        "\((duration / .seconds(1)).formatted(.number.precision(.fractionLength(2)).locale(locale))) s"
    }

    private static func number(_ count: Int) -> String { count.formatted(.number.locale(locale)) }

    static func day(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .standard, locale: locale))
    }
}

private extension Milestone {
    static let inOrder: [Milestone] = [.transcript, .pictures, .asked, .firstText, .firstInk, .firstSpeech, .firstSound]

    var reportName: String {
        switch self {
        case .released: "Keys up"
        case .transcript: "Words understood"
        case .pictures: "Pictures ready"
        case .asked: "Question sent"
        case .firstText: "Claude's first word"
        case .firstInk: "First thing to see"
        case .firstSpeech: "First sentence"
        case .firstSound: "First sound"
        }
    }
}
