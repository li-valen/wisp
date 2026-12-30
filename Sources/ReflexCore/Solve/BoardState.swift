import Foundation

/// A board as plain data: a name for each cell, row by row, and whatever else a solver has put beside it, as whose turn it is. Wisp knows the names and nothing of
/// what they mean. It is JSON on the way to a solver and back, so nobody can change somebody else's.
struct BoardState: Equatable, Sendable {
    /// For what nobody can know before.
    static let unknown = "*"

    let cells: [[String]]
    /// All of it, with the cells as `b`.
    let json: String

    var rows: Int { cells.count }
    var columns: Int { cells.first?.count ?? 0 }
    var isKnown: Bool { !cells.joined().contains(Self.unknown) }
    var names: Set<String> { Set(cells.joined()) }

    /// Nil if it is no board, or a larger one than anybody plays on.
    init?(json: String) {
        guard json.utf8.count <= 60_000, let all = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] else { return nil }
        self.init(all)
    }

    init?(_ all: [String: Any]) {
        guard let rows = all["b"] as? [Any], let cells = Self.cells(rows) else { return nil }
        self.init(cells: cells, beside: all)
    }

    /// - Parameter beside: What goes with the cells. A `b` in it does not count.
    init?(cells: [[String]], beside: [String: Any] = [:]) {
        guard let width = cells.first?.count, width > 0, cells.count <= 40, width <= 40, cells.allSatisfy({ $0.count == width }) else { return nil }
        guard let data = try? JSONSerialization.data(withJSONObject: beside.merging(["b": cells]) { $1 }, options: [.sortedKeys]) else { return nil }
        (self.cells, json) = (cells, String(decoding: data, as: UTF8.self))
    }

    /// Rows as Claude writes them: names in an array, names with spaces between them, or a sign for each cell.
    static func cells(_ rows: [Any]) -> [[String]]? {
        let cells = rows.compactMap { row -> [String]? in
            if let names = row as? [Any] { return names.map { ($0 as? String) ?? (($0 as? NSNumber).map { "\($0)" } ?? "") } }
            guard let text = row as? String else { return nil }
            let words = text.split(separator: " ").map(String.init)
            return words.count > 1 ? words : text.map(String.init)
        }
        guard cells.count == rows.count, let width = cells.first?.count, width > 0, cells.allSatisfy({ $0.count == width && $0.allSatisfy { $0.count <= 12 } }) else { return nil }
        return cells
    }

    /// The same with other cells.
    func with(_ cells: [[String]]) -> BoardState? { BoardState(cells: cells, beside: facts) }

    var facts: [String: Any] { ((try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] ?? [:]).filter { $0.key != "b" } }

    /// Whether these cells can be this board, `*` for whatever there is.
    func allows(_ seen: [[String]]) -> Bool {
        seen.count == cells.count && zip(cells, seen).allSatisfy { one, other in one.count == other.count && zip(one, other).allSatisfy { $0 == Self.unknown || $0 == $1 } }
    }

    /// For Claude, short.
    var text: String { Self.text(cells) }

    static func text(_ cells: [[String]]) -> String {
        let isShort = cells.joined().allSatisfy { $0.count == 1 }
        return cells.map { $0.joined(separator: isShort ? "" : " ") }.joined(separator: " / ")
    }
}

/// A move as the solver has written it, in JSON. What it means only the solver knows.
struct BoardMove: Equatable, Sendable {
    let json: String

    init(json: String) { self.json = json }
    /// As an engine writes it.
    init(text: String) { json = "\"" + text.filter { $0.isASCII && ($0.isLetter || $0.isNumber) } + "\"" }

    /// For Claude, and never long.
    var text: String { String(json.replacingOccurrences(of: "\"", with: "").prefix(60)) }
}

/// A cell, counted from the top left corner of the board of the solver.
struct BoardCell: Hashable, Sendable {
    let row: Int, column: Int
}
