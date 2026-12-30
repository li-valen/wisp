import LiveWatchCore
import WispHandsCore

/// What moves a piece, as Claude has read it from the page or knows it.
struct FallingKeys {
    enum Deed: String, CaseIterable { case left, right, turn, drop }

    private let chords: [Deed: KeyChord]
    /// Beside the board: where the next piece is shown, and the number that tells how it went.
    let next: PixelRect?, count: PixelRect?

    /// Nil if the call names no keys, so nothing falls there.
    init?(_ all: [String: Any]) throws {
        guard let names = all["keys"] as? [String: Any] else { return nil }
        chords = names.reduce(into: [:]) { chords, one in
            guard let deed = Deed(rawValue: one.key.lowercased()), let name = one.value as? String else { return }
            chords[deed] = Self.chord(name)
        }
        guard chords[.left] != nil, chords[.right] != nil else { throw PlayOrder.Mistake(words: "keys needs left and right, and turn and drop if there are any, each a key such as \"left\", \"a\" or \"space\".") }
        (next, count) = (PlayOrder.area(all["next"]), PlayOrder.area(all["count"]))
    }

    subscript(_ deed: Deed) -> KeyChord? { chords[deed] }

    private static let names = [" ": "space", "arrowleft": "left", "arrowright": "right", "arrowup": "up", "arrowdown": "down", "return": "enter"]

    /// Nil for anything with a modifier key.
    static func chord(_ name: String) -> KeyChord? {
        KeyChord(parsing: names[name.lowercased()] ?? name.lowercased()).flatMap { $0.modifiers.isEmpty ? $0 : nil }
    }
}

/// What the page has shown of how it takes keys: how long until one can be seen, how close together they may come, and how fast things fall.
struct FallingPace {
    /// Between two keys, and from a key to the picture that shows it, in seconds.
    private(set) var gap = 0.02, answer = 0.08
    /// For one row.
    private(set) var row = 1.0
    /// How long a key stays down. Mostly no time at all is enough.
    private(set) var hold = 0.0
    /// The same for the drop. Nobody waits for that: the next piece is not there yet. A page that takes it for a key that stays down drops the next piece as well.
    private(set) var dropHold = 0.05
    private var isMeasured = false, good = 0

    /// So long nobody takes a key for lost.
    var patience: Double { min(max(answer * 2.5, 0.08), 0.4) }

    func answered(in seconds: Double) -> FallingPace {
        var next = self
        next.answer = answer * 0.8 + min(seconds, 0.4) * 0.2
        next.good += 1
        if next.good > 25 { (next.gap, next.good) = (max(gap * 0.8, 0.012), 0) }
        return next
    }

    var holdingLonger: FallingPace {
        var next = self
        next.dropHold = min(dropHold * 1.6, 0.16)
        return next
    }

    /// Something got lost, so the page wants more time for each.
    var slower: FallingPace {
        var next = self
        next.hold = min(max(hold * 1.7, 0.02), 0.08)
        (next.gap, next.answer, next.good) = (min(gap * 1.5, 0.12), min(answer * 1.2, 0.2), 0)
        return next
    }

    func fell(_ rows: Int, in seconds: Double) -> FallingPace {
        guard rows > 0, seconds > 0 else { return self }
        var next = self
        (next.row, next.isMeasured) = (isMeasured ? row * 0.5 + seconds / Double(rows) * 0.5 : seconds / Double(rows), true)
        return next
    }

    /// How far a piece comes down while so many keys are pressed and seen.
    func falls(during keys: Int) -> Int { Int(((Double(keys) * (gap + hold) + answer * 1.5) / max(row, 0.005)).rounded(.up)) }
}

/// What the turn key has made of each shape so far. How a game turns its pieces nobody has to know before: it shows.
struct FallingTurns {
    private var known: [FallingPiece.Shape: (to: FallingPiece.Shape, across: Int)] = [:]

    /// How often the key was pressed. If it has never turned anything it is not the one.
    var presses = 0
    var isDead: Bool { known.isEmpty && presses > 3 }

    enum Way: Equatable { case known(presses: Int, across: Int), unknown, never }

    func way(from shape: FallingPiece.Shape, to other: FallingPiece.Shape) -> Way {
        var (now, presses, across, seen) = (shape, 0, 0, Set([shape]))
        while now != other {
            guard let next = known[now] else { return .unknown }
            (now, presses, across) = (next.to, presses + 1, across + next.across)
            if now != other, !seen.insert(now).inserted { return .never }
        }
        return .known(presses: presses, across: across)
    }

    /// At an edge a piece is pushed inwards, which says nothing about the middle.
    func learning(_ old: FallingPiece, _ new: FallingPiece, columns: Int) -> FallingTurns {
        guard known[old.shape] == nil, old.shape != new.shape, min(old.column, new.column) > 0, max(old.right, new.right) < columns - 1 else { return self }
        var next = self
        next.known[old.shape] = (new.shape, new.column - old.column)
        return next
    }
}
