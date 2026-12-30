import Foundation
import LiveWatchCore
import WispHandsCore

/// What Claude writes into `play({…})` or `advise({…})`: which solver, where the board is and how it stands. It is read as data, never run.
struct PlayOrder {
    /// A call that makes no sense, in words that Claude can mend it by.
    struct Mistake: Error, Equatable { let words: String }

    let name: String
    let against: String?
    let grid: BoardGrid
    /// By the cells of the solver.
    let see: [[String]]
    let paint: BoardPaint
    let have: [String: Any]
    let letsThemBegin: Bool
    /// How strong it shall play, as a rating. Nil for as well as it can.
    let level: Int?
    /// Where the person's clock is.
    let clock: PixelRect?
    /// The move that they ask about.
    let move: BoardMove?
    /// What to tell the person once a puzzle is solved.
    let say: String?
    /// For a game in which something falls: what moves it.
    let falling: FallingKeys?

    init(json: String) throws {
        guard json.utf8.count <= 20_000, let all = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] else { throw Mistake(words: "play needs one object.") }
        guard let what = all["what"] as? String, let name = SolverOrder.name(what) else { throw Mistake(words: "what is missing: the name of the solver.") }
        guard all["against"] is String else { throw Mistake(words: "against is missing: \"nobody\", \"chance\", \"computer\" or \"person\".") }
        guard let rows = all["see"] as? [Any], let cells = BoardState.cells(rows) else {
            throw Mistake(words: "see has rows of different lengths, or none: \(Self.lengths(all["see"])).")
        }
        guard let from = Self.place(all["from"]), let to = Self.place(all["to"]) else { throw Mistake(words: "from and to have to be [x,y], the middles of the first and the last cell.") }
        let isTurned = Self.isYes(all["turned"])
        guard let grid = BoardGrid(from: from, to: to, rows: cells.count, columns: cells[0].count, isTurned: isTurned) else {
            throw Mistake(words: "from and to do not go with \(cells.count) rows and \(cells[0].count) columns.")
        }
        (self.name, self.grid, against) = (name, grid, all["against"] as? String)
        see = isTurned ? cells.reversed().map { $0.reversed() } : cells
        let shades = (all["paint"] as? [String: Any] ?? [:]).compactMapValues { ($0 as? String).flatMap(BoardPaint.shade) }
        paint = BoardPaint(shades)
        have = all["have"] as? [String: Any] ?? [:]
        letsThemBegin = (all["first"] as? String)?.lowercased() == "them"
        level = (all["level"] as? NSNumber).map { min(max($0.intValue, 100), 4_000) }
        (clock, falling) = (Self.area(all["clock"]), try FallingKeys(all))
        move = all["move"].flatMap(Self.move)
        say = (all["say"] as? String).map { String($0.prefix(200)) }
    }

    private static func lengths(_ see: Any?) -> String {
        guard let rows = see as? [Any] else { return "there is no list" }
        return rows.map { "\((BoardState.cells([$0])?.first?.count).map(String.init) ?? "?")" }.joined(separator: ", ")
    }

    private static func isYes(_ value: Any?) -> Bool { (value as? NSNumber)?.boolValue ?? false }

    private static func place(_ value: Any?) -> (x: Double, y: Double)? {
        guard let two = value as? [NSNumber], two.count == 2 else { return nil }
        return (two[0].doubleValue, two[1].doubleValue)
    }

    static func area(_ value: Any?) -> PixelRect? {
        (value as? [NSNumber]).flatMap { $0.count == 4 ? PixelRect(x: $0[0].intValue, y: $0[1].intValue, width: $0[2].intValue, height: $0[3].intValue) : nil }
    }

    private static func move(_ value: Any) -> BoardMove? {
        (try? JSONSerialization.data(withJSONObject: value, options: .fragmentsAllowed)).map { BoardMove(json: String(decoding: $0, as: UTF8.self)) }
    }
}

