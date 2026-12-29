import Foundation
import WispCore
import WispHandsCore

/// What the slip under the menu bar says about a task: what it does now, and the last steps before that.
///
/// Others may see the screen. So the names of apps, buttons and sites stand there and nothing else: not what was typed, which keys were pressed, what a window, a row
/// or a link is called, and nothing that repeats a typed text.
struct WorkNews: Equatable {
    struct Step: Equatable {
        enum State { case underWay, done, failed }

        let words: String
        let state: State
    }

    /// As many as hang below the slip.
    static let mostSteps = 5
    /// A longer name is more than a name: "Dinner with Sam, 7 PM to 9 PM".
    static let longestName = 28

    static let waiting = "Waiting for you"
    static let beginning = "Working"

    private(set) var steps: [Step] = []
    private(set) var isWaiting = false
    /// The app that the last step was in, as far as that is known.
    private(set) var app: String?
    private var now: String?
    /// What a program of Claude's does that goes on by itself, in Claude's words.
    private var program: String?

    /// The one line on the slip.
    var line: String { isWaiting ? Self.waiting : program ?? now ?? Self.beginning }

    // MARK: - While it goes on

    /// The step may still have to be asked about, or fly there.
    func approaching(_ command: HandCommand, _ aim: Aim, hiding typed: TypedText = TypedText()) -> WorkNews {
        guard let words = Self.words(for: command, aim, hiding: typed) else { return self }
        return changed { ($0.now, $0.app) = (words, Self.app(of: command, aim) ?? app) }
    }

    /// The same thing twice in a row, as a text of several lines, is one step.
    func beginning(_ command: HandCommand, _ aim: Aim, hiding typed: TypedText = TypedText()) -> WorkNews {
        guard let words = Self.words(for: command, aim, hiding: typed) else { return self }
        let earlier = steps.last == Step(words: words, state: .done) ? steps.dropLast() : steps[...]
        return approaching(command, aim, hiding: typed).changed {
            $0.steps = Array((earlier + [Step(words: words, state: .underWay)]).suffix(Self.mostSteps))
        }
    }

    func ending(hasWorked: Bool) -> WorkNews {
        guard let last = steps.last, last.state == .underWay else { return self }
        return changed { $0.steps = steps.dropLast() + [Step(words: last.words, state: hasWorked ? .done : .failed)] }
    }

    /// Nothing of it was done yet, and it will be tried again.
    func postponing() -> WorkNews { steps.last?.state == .underWay ? changed { $0.steps = steps.dropLast() } : self }

    /// Claude sees what came of the steps, and thinks.
    func looking(at app: String?, isReading: Bool) -> WorkNews {
        let app = app.flatMap(Self.short)
        return changed { $0.now = isReading ? "Reading the page" : app.map { "Looking at \($0)" } ?? "Looking" }
    }

    /// Nil once it is over.
    func playing(_ words: String?) -> WorkNews { changed { $0.program = words } }

    func waiting(_ isWaiting: Bool) -> WorkNews { changed { $0.isWaiting = isWaiting } }

    private func changed(_ change: (inout WorkNews) -> Void) -> WorkNews {
        var next = self
        change(&next)
        return next
    }

    // MARK: - When it is over

    /// What came of it, and whether that is good news. By the hands, and not by what Claude says.
    struct End: Equatable {
        let words: String
        var isDone = false
    }

    /// Nil if nothing more has to be said: they have stopped it themselves, or the answer to their question comes now.
    func end(of trace: TaskTrace, by outcome: HandsOutcome?) -> End? {
        switch trace.end {
        case .finished where outcome == .answered, .stopped(.escape), .stopped(.app), .stopped(.declined), nil: nil
        case .finished: trace.hasDone ? End(words: app.map { "Done in \($0)" } ?? "Done", isDone: true) : nil
        case .nothingDone: End(words: "Nothing was changed")
        case .stopped, .gaveUp, .broke: End(words: trace.hasDone ? "Only part of it is done" : "Not done")
        }
    }

    // MARK: - Words

    /// Nil for what is no step.
    private static func words(for command: HandCommand, _ aim: Aim, hiding typed: TypedText) -> String? {
        let app = app(of: command, aim), place = app.map { " in \($0)" } ?? ""
        switch command {
        case .click:
            guard let name = name(of: aim, hiding: typed) else { return "Clicking" + place }
            return (aim.context.kind == .item ? "Choosing " : "Clicking ") + name
        case .type where aim.context.kind == .popup: return "Choosing" + place
        case .type: return "Typing" + (app.map { " into \($0)" } ?? "")
        case .key: return "Pressing keys" + place
        case .open: return "Opening " + (app ?? "it")
        case .focus: return "Going to " + (app ?? "it")
        case .scroll: return "Scrolling" + place
        case .drag: return "Dragging" + place
        case .wait: return "Waiting" + (app.map { " for \($0)" } ?? " a moment")
        case let .menu(titles):
            let title = titles.last.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".… ")) }
            return "Choosing" + (title.flatMap { shown($0, hiding: typed) }.map { " \($0)" } ?? place)
        case .done: return nil
        }
    }

    /// What it is done in, or what it opens.
    private static func app(of command: HandCommand, _ aim: Aim) -> String? {
        switch command {
        case let .open(name): opened(name)
        case let .focus(app): short(app)
        default: aim.context.app.flatMap { short($0.name) }
        }
    }

    /// An app, the site of an address, or the last part of a path.
    private static func opened(_ name: String) -> String? {
        if name.hasPrefix("~") || name.hasPrefix("/") { return name.split(separator: "/").last.map(String.init).flatMap(short) }
        guard name.contains(where: { ":/@?".contains($0) }) else { return short(name) }
        if name.lowercased().hasPrefix("mailto:") || !name.contains("/"), name.contains("@") { return "a mail" }
        let host = URL(string: name.contains("://") ? name : "https://" + name)?.host()
        return host.map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 }.flatMap(short) ?? "a page"
    }

    /// Only of what is there to be pressed. Rows, links and fields are called like what is in them.
    private static func name(of aim: Aim, hiding typed: TypedText) -> String? {
        switch aim.context.kind {
        case .button, .checkbox, .switch, .radio, .tab, .popup, .item, .disclosure: shown(aim.context.name, hiding: typed)
        case .link, .field, .search, .area, .password, .combo, .slider, .stepper, .row, .cell, nil: nil
        }
    }

    private static func shown(_ name: String, hiding typed: TypedText) -> String? {
        short(name).flatMap { typed.hidden(in: $0) == $0 && !Secrets.isOne($0) ? $0 : nil }
    }

    private static func short(_ name: String) -> String? {
        let name = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return name.isEmpty || name.count > longestName ? nil : name
    }
}
