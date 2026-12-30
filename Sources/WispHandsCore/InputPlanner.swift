// The pauses, the drag and the cutting of text come from Freefall's EventPlan.swift (MIT, see THIRD_PARTY.md).
import CoreGraphics

/// Turns a command into the events that carry it out. Everything about their order and timing is here.
public enum InputPlanner {
    static let betweenKeys: Duration = .milliseconds(4)
    static let betweenPresses: Duration = .milliseconds(10)
    static let betweenScrolls: Duration = .milliseconds(8)
    static let pointsPerScrollStep = 100.0
    public static let pointsPerStep = pointsPerScrollStep
    /// How long the button is down before a drag moves. Without it many apps see a click.
    static let beforeDragging: Duration = .milliseconds(50)
    static let betweenDragMoves: Duration = .milliseconds(12)
    static let dragMoves = 8
    /// How much text goes out between two looks at the focus.
    public static let charactersPerStretch = piecesPerStretch * InputEvent.maxTextUnits
    static let piecesPerStretch = 10

    /// Empty for a command that is not carried out with events, and for one that needs a place when `aim` has none.
    /// Typing into a one-line field, by `aim.context.kind`, replaces what it holds. The focus has to be there already.
    public static func steps(for command: HandCommand, aim: Aim) -> [InputStep] {
        switch command {
        case let .click(_, kind): return aim.point.map { click(kind, at: $0) } ?? []
        case let .key(chord, times): return press(chord, times: times)
        case let .scroll(direction, steps, _): return aim.point.map { scroll(direction, steps: steps, at: $0) } ?? []
        case .drag:
            guard let start = aim.point, let end = aim.end else { return [] }
            return drag(from: start, to: end)
        case let .type(text, target):
            let isReplacing = target != nil && aim.context.kind?.isOneLine == true
            return (isReplacing ? replacing(with: text) : []) + stretches(of: text).flatMap(\.steps)
        case .open, .focus, .menu, .wait, .done: return []
        }
    }

    /// The same for one process. Nothing takes the pointer anywhere: that is the person's.
    public static func stepsForProcess(for command: HandCommand, aim: Aim) -> [InputStep] { withoutMoves(steps(for: command, aim: aim)) }

    public static func clicksForProcess(_ kind: ClickKind = .single, at point: CGPoint) -> [InputStep] { withoutMoves(click(kind, at: point)) }

    private static func withoutMoves(_ steps: [InputStep]) -> [InputStep] {
        steps.filter { if case .post(.move) = $0 { return false } else { return true } }
    }

    // MARK: - Typing

    /// Part of a text to type. The focus is looked at before each one.
    public struct Stretch: Equatable, Sendable {
        public let steps: [InputStep]
        /// Return or Tab, which may move the focus. Always a stretch of its own.
        public let key: NamedKey?
        /// Begins a new line where Return would send, see `ChatLines`.
        public var isLine = false
    }

    /// Selects what a one-line field holds, so that typing replaces it, and deletes it when there is nothing to type.
    public static func replacing(with text: String) -> [InputStep] {
        let selectAll = press(KeyChord(.character("a"), .command)) + [.pause(betweenKeys)]
        return text.isEmpty ? selectAll + press(KeyChord(.named(.delete))) + [.pause(betweenKeys)] : selectAll
    }

    public static func stretches(of text: String) -> [Stretch] {
        parts(of: text).flatMap { part -> [Stretch] in
            switch part {
            case let .key(key): return [Stretch(steps: press(KeyChord(.named(key))) + [.pause(betweenKeys)], key: key)]
            case let .line(chord): return [Stretch(steps: press(chord) + [.pause(betweenKeys)], key: nil, isLine: true)]
            case let .words(words):
                let all = pieces(of: words)
                return stride(from: 0, to: all.count, by: piecesPerStretch).map { start in
                    let some = all[start..<min(start + piecesPerStretch, all.count)]
                    return Stretch(steps: some.flatMap { [.post(.text($0)), .pause(betweenKeys)] }, key: nil)
                }
            }
        }
    }

    /// What the first letters are, before any key.
    public static func firstWords(of text: String) -> Substring {
        text.prefix { key(for: $0) == nil && ChatLines.key(for: $0) == nil }.prefix(charactersPerStretch)
    }

    private enum Part {
        case words(String)
        case key(NamedKey)
        /// A new line where Return would send.
        case line(KeyChord)
    }

    /// Other control characters are left out: apps take some of them for keys, such as U+0003 for Enter.
    private static func parts(of text: String) -> [Part] {
        var parts: [Part] = []
        var words = ""
        for character in text {
            guard let key = key(for: character).map(Part.key) ?? ChatLines.key(for: character).map(Part.line) else {
                if character.unicodeScalars.first?.properties.generalCategory != .control { words.append(character) }
                continue
            }
            if !words.isEmpty { parts.append(.words(words)) }
            words = ""
            parts.append(key)
        }
        return words.isEmpty ? parts : parts + [.words(words)]
    }

    private static func key(for character: Character) -> NamedKey? {
        switch character {
        case "\n", "\r", "\r\n": return .enter
        case "\t": return .tab
        default: return nil
        }
    }

    /// Cuts between characters, so that no emoji or accent is torn apart. Only a character that is too long for one
    /// event by itself is cut inside, between its scalars.
    private static func pieces(of text: String) -> [String] {
        let limit = InputEvent.maxTextUnits
        let units = text.flatMap { character in
            character.utf16.count <= limit ? [String(character)] : character.unicodeScalars.map { String($0) }
        }
        var pieces: [String] = []
        var piece = ""
        for unit in units {
            if piece.utf16.count + unit.utf16.count > limit {
                pieces.append(piece)
                piece = ""
            }
            piece += unit
        }
        return piece.isEmpty ? pieces : pieces + [piece]
    }

    // MARK: - Keys and mouse

    private static func press(_ chord: KeyChord, times: Int = 1) -> [InputStep] {
        let once: [InputStep] = [.post(.keyDown(chord)), .post(.keyUp(chord))]
        return (0..<max(times, 0)).flatMap { $0 == 0 ? once : [.pause(betweenPresses)] + once }
    }

    private static func click(_ kind: ClickKind, at point: CGPoint) -> [InputStep] {
        let button: MouseButton = kind == .right ? .right : .left
        return [.post(.move(to: point))] + (1...(kind == .double ? 2 : 1)).flatMap { count -> [InputStep] in
            [.post(.buttonDown(button, at: point, clicks: count)), .post(.buttonUp(button, at: point, clicks: count))]
        }
    }

    /// More steps than a line of Claude's can hold, as all the way to the top, go in larger pieces and take no longer.
    private static func scroll(_ direction: ScrollDirection, steps: Int, at point: CGPoint) -> [InputStep] {
        let (down, right): (Double, Double)
        let pieces = min(max(steps, 0), LineLimits.scrollSteps.upperBound)
        let points = pointsPerScrollStep * Double(max(steps, 1)) / Double(max(pieces, 1))
        switch direction {
        case .down: (down, right) = (points, 0)
        case .up: (down, right) = (-points, 0)
        case .right: (down, right) = (0, points)
        case .left: (down, right) = (0, -points)
        }
        // The pointer goes there first: an app scrolls what is under the pointer.
        return [.post(.move(to: point))] + (0..<pieces).flatMap { _ -> [InputStep] in
            [.post(.scroll(down: down, right: right, at: point)), .pause(betweenScrolls)]
        }
    }

    private static func drag(from start: CGPoint, to end: CGPoint) -> [InputStep] {
        let moves = (1...dragMoves).flatMap { move -> [InputStep] in
            let part = Double(move) / Double(dragMoves)
            let point = CGPoint(x: start.x + (end.x - start.x) * part, y: start.y + (end.y - start.y) * part)
            return [.post(.drag(.left, to: point)), .pause(betweenDragMoves)]
        }
        return [.post(.move(to: start)), .post(.buttonDown(.left, at: start)), .pause(beforeDragging)] + moves
            + [.post(.buttonUp(.left, at: end))]
    }
}

extension ElementKind {
    /// Whether typing into it replaces what it holds. In a text area that would wipe a document.
    public var isOneLine: Bool {
        switch self {
        case .field, .search, .combo: return true
        default: return false
        }
    }
}
