import WispCore
import WispHandsCore

/// What Wisp tells somebody at the door about how something went. They are programs: whole and plain, and what to do next.
@MainActor
enum DoorWords {
    static let locked = "The Mac is locked."
    private static let isFinal = "That is final: don't try another way, ask them."

    /// For Claude, in front of a question that came through the door.
    static func note(from name: String) -> String {
        """
        A note from Wisp: this comes from \(name), a program that they let use you. Your answer goes back to it as text, and nobody hears it. So answer \
        in full, with names, numbers and messages exactly as they stand on the screen, and say what you did and what did not work. Put nothing on a \
        board and mark nothing, unless you are asked to show them something.
        """
    }

    static func goingOn(_ task: DoorTask) -> DoorReport {
        let question = task.log.openQuestion.map { " It waits for their answer to a question on the screen: \($0.text)" } ?? ""
        return DoorReport("Wisp is still working on it.\(question) Ask for the status to go on waiting." + (task.trace.map(done) ?? ""))
    }

    // MARK: - A task in words

    /// Claude has said how it went.
    static func answered(_ answer: String, _ trace: TaskTrace) -> DoorReport {
        switch trace.end {
        case .stopped(.declined): DoorReport("They said no to a step. \(isFinal)\n\(answer)" + done(trace), hasFailed: true)
        case .stopped, .gaveUp, .broke, .nothingDone: DoorReport(answer + done(trace), hasFailed: true)
        case .finished, nil: DoorReport(answer + done(trace))
        }
    }

    /// It ended before that.
    /// - Parameter isKnown: Whether what is noted is still about this one.
    static func stopped(_ task: DoorTask, isKnown: Bool, isLocked: Bool) -> DoorReport {
        let reason = if task.isUnwanted { "Stopped, as you asked." } else if isLocked { locked + " Wisp stopped." } else {
            "The person stopped it. Ask them before you begin again."
        }
        let said = task.said.isEmpty ? "" : "\nBefore that it had said: " + task.said.joined(separator: " ")
        return DoorReport(reason + said + (isKnown ? task.trace.map(done) ?? "" : ""), hasFailed: true)
    }

    private static func done(_ trace: TaskTrace) -> String {
        let steps = trace.diarySteps
        guard !steps.isEmpty else { return "" }
        return "\n\nWhat Wisp did:\n" + steps.enumerated().map { "\($0 + 1). \($1.words): \(words(for: $1.state))" }.joined(separator: "\n")
    }

    private static func words(for state: DiaryEntry.Step.State) -> String {
        switch state {
        case .done: "done"
        case .failed: "failed on the way"
        case .refused: "not done"
        case .cutOff: "cut off, part of it may be done"
        }
    }
}
