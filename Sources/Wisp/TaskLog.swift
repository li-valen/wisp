import WispHandsCore

/// Keeps what the hands did for the last answer, so that the person hears how far it got and Claude hears with the next question what is true.
/// `HandsLink` owns it. In memory only.
@MainActor
final class TaskLog {
    private(set) var trace = TaskTrace()
    /// What the person was asked last. There can be a command in it that somebody has typed.
    private(set) var lastQuestion: RiskQuestion?
    /// The same while it waits for an answer.
    private(set) var openQuestion: RiskQuestion?

    /// What they have said to it last, until a step has come of that. It may hold anything, so it is for their own eyes only.
    private(set) var said: String?

    /// The step that began last, and the window that it was for.
    private(set) var lastStep: (command: HandCommand, app: WispHandsCore.FrontApp?)?

    /// How earlier tasks were done, and the one that goes on: what they asked for, its steps, and whether Claude had to look again for it.
    private(set) var ways = KnownWays()
    private var way = Way()
    private struct Way {
        var request = "", steps: [KnownWays.Step] = [], hasLooked = false
        /// Then nobody knows which clicks led there.
        var hasReflex = false
        /// They have said something in the middle of it.
        var isChanged = false
    }

    /// What went out with the last question, until that was answered.
    private var told: String?

    /// What Claude has to know about the task before. Looking it up changes nothing: the question may never go out.
    var note: String? { trace.note ?? told }

    /// A question goes to Claude. What came before is told with it. If nothing comes of that, as when they say it again at once, the next
    /// question tells it again.
    func begin() { (told, trace, lastStep, lastQuestion, said) = (note, TaskTrace(), nil, nil, nil) }
    /// From before Wisp was started again.
    func recall(_ note: String?) { told = note }
    func forget() {
        (told, trace, lastStep, lastQuestion, said) = (nil, TaskTrace(), nil, nil, nil)
        (ways, way) = (KnownWays(), Way())
    }

    /// Claude is asked for the first time about these words of theirs, or once more in the same task.
    func asks(for request: String) { way = Way(request: request) }
    func looksAgain() { way.hasLooked = true }

    func note(_ news: HandsNews) {
        switch news {
        case let .began(command, aim):
            trace = trace.beginning(command, at: aim)
            (lastStep, said) = ((command, aim.context.app), nil)
            way.steps.append(KnownWays.Step(command, at: aim))
        case let .ended(hasWorked):
            trace = trace.ending(hasWorked: hasWorked)
            if !hasWorked { way.steps = way.steps.dropLast() }
        case .postponed:
            trace = trace.postponing()
            way.steps = way.steps.dropLast()
        }
    }

    /// A program goes on by itself, with any number of clicks. For the log it is one step.
    func reflexBegan(_ words: String) { (trace, way.hasReflex) = (trace.beginningReflex(words), true) }
    func reflexEnded(_ report: ReflexReport) { trace = trace.endingReflex(report) }

    func answered(_ question: RiskQuestion, isYes: Bool) {
        guard openQuestion != nil else { return }  // they have said something else instead, which is no "no"
        (trace, openQuestion) = (trace.answering(question, isYes: isYes), nil)
    }
    /// They have said this to the task that goes on, and `said` keeps it until the next step begins. Its first words do not say any more what the steps are for.
    func heard(_ words: String) { (said, openQuestion, way.isChanged) = (words, nil, true) }
    func asked(_ question: RiskQuestion) { (lastQuestion, openQuestion) = (question, question) }
    func failed(_ failure: HandsFailure) {
        trace = trace.failing(failure)
        // The app has changed, or it was about something else after all.
        if failure == .notThere { ways = ways.forgetting(way.request) }
    }
    func end(_ end: TaskTrace.End) {
        trace = trace.ended(end)
        if end == .finished { told = nil }
        // What Claude has written in one go it knows already.
        let isWorthKeeping = way.hasLooked && !way.hasReflex && !way.isChanged && trace.failure == nil && trace.doneRisk == nil
        if trace.end == .finished, isWorthKeeping { ways = ways.adding(way.steps, for: way.request) }
        way = Way()
    }

    // MARK: - What Wisp says

    /// The person stopped it. Whatever cannot be taken back is said, or somebody would do it a second time.
    var wordsForStop: String {
        ["Stopped.", whatIsDone].compactMap { $0 }.joined(separator: " ")
    }

    /// The next question has ended it.
    var wordsForEnd: String { ["I stopped what I was doing.", whatIsDone].compactMap { $0 }.joined(separator: " ") }

    var whatIsDone: String? {
        switch trace.doneRisk {
        case .send: "It was already sent."
        case .delete: "It was already deleted."
        case .pay: "It was already paid."
        case .submit: "It was already handed in."
        case nil: trace.hasDone ? "Part of it is done." : nil
        }
    }

    /// Nobody said yes in time, which is no no.
    func words(forNoAnswerTo question: RiskQuestion?) -> String {
        "I didn't \(question?.deed ?? "do it"), because you didn't answer."
    }

    func words(forGivingUp limit: HandsLimit) -> String {
        if limit == .busy {
            return "You were using the window I work in, so I stopped here." + (trace.hasDone ? " Part of it is done." : "")
        }
        if limit == .circles { return "I kept trying the same thing and nothing changed, so I stopped here." + (trace.hasDone ? " Part of it is done." : "") }
        guard limit == .failures else {
            return "This is taking too long, so I stopped here." + (trace.hasDone ? " Part of it is done." : "")
        }
        let reason = trace.failure?.inWords
        if trace.hasDone { return "I did part of it, but then \(reason ?? "it did not work"), so I stopped here." }
        return "That did not work\(reason.map { ": \($0)" } ?? ""), so I stopped here."
    }
}

private extension HandsFailure {
    /// Why it did not work, for somebody who only listens. No name from the screen. Nil when only Claude can make something of it.
    var inWords: String? {
        switch self {
        case .gone: "something I needed was no longer there"
        case .notThere: "I could not find something I needed"
        case .covered: "something else was in front of it"
        case .dimmed: "a button I needed was dimmed"
        case .passwordField: "it needs your password"
        case .notFilledIn: "a field did not take what I typed"
        case .noFocus, .focusLeft: "no text field took what I typed"
        case .noSuchApp: "I could not find the app"
        case .noSuchMenu: "I could not find the menu item"
        case .refusedAddress: "I can't open an address of that kind"
        case .notAnswering: "the app did not answer"
        case .windowClosed: "the window I worked in was closed"
        case .onlyInFront: "it needed its window in front"
        case .mouseMoves: "the mouse never rested long enough for a click"
        case .opensMenu: "somebody has to choose from a menu"
        case .permissionQuestion: "macOS asks something that only you can answer"
        case .interrupted: "I had to give your keyboard back"
        case .theirCursor: "you had moved the cursor"
        case .theirClipboard: "you had copied something yourself"
        case .theirWindow: "it would have opened in the window you are using"
        case .sentTooEarly: "the first line went out by itself"
        case .unwantedLoss: "it would have lost something for good"
        case .reflex: "it could not go on by itself there"
        case .system: "macOS did not let me"
        case .unreadable, .offScreen, .noPicture, .noName, .unknownLine, .onlyAsked, .strangeAddress, .theySpoke, .notAnswered: nil
        }
    }
}
