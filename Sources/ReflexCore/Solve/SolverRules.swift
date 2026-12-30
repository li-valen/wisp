import Foundation

/// The rules that Claude has written, asked one at a time. They never ask the solver, and nothing is done on the screen that they do not allow.
struct SolverRules {
    static let ruleTime = 1.0
    private static let mostReplies = 2_000

    let world: SolverWorld
    let isOver: () -> Bool

    init(_ world: SolverWorld, isOver: @escaping () -> Bool = { false }) { (self.world, self.isOver) = (world, isOver) }

    /// Whether somebody else moves in between.
    var hasOther: Bool { world.functions.contains(.replies) }

    /// Nil if the rules forbid it.
    func after(_ state: BoardState, _ move: BoardMove) throws -> BoardState? {
        guard let json = try world.call(.after, [state.json, move.json], within: Self.ruleTime, isOver: isOver), json != "false" else { return nil }
        guard let next = BoardState(json: json), next.rows == state.rows, next.columns == state.columns else { throw SolverTrouble.odd("no board of the same size", in: "after") }
        return next
    }

    func won(_ state: BoardState) throws -> Bool {
        guard world.functions.contains(.won) else { return false }
        guard let json = try world.call(.won, [state.json], within: Self.ruleTime, isOver: isOver) else { return false }
        return !["false", "0", "\"\""].contains(json)
    }

    /// Every board that the other side can make of this one.
    func replies(_ state: BoardState) throws -> [BoardState] {
        guard let json = try world.call(.replies, [state.json], within: Self.ruleTime * 2, isOver: isOver) else { return [] }
        guard let all = SolverWorld.array(json), all.count <= Self.mostReplies else { throw SolverTrouble.odd("no list of boards", in: "replies") }
        return try all.map { one in
            guard let next = (one as? [String: Any]).flatMap(BoardState.init), next.rows == state.rows, next.columns == state.columns else { throw SolverTrouble.odd("no list of boards", in: "replies") }
            return next
        }
    }

    func solve(_ state: BoardState, within seconds: Double) throws -> [BoardMove] {
        guard let json = try world.call(.solve, [state.json], within: seconds, isOver: isOver) else { return [] }
        guard let moves = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [Any], moves.count <= 5_000 else { throw SolverTrouble.odd("no list of moves", in: "solve") }
        return moves.compactMap(Self.json).map(BoardMove.init(json:))
    }

    /// For an engine.
    func position(_ state: BoardState) throws -> String {
        let json = try world.call(.fen, [state.json], within: Self.ruleTime, isOver: isOver) ?? ""
        guard let text = (try? JSONSerialization.jsonObject(with: Data(json.utf8), options: .fragmentsAllowed)) as? String, !text.isEmpty, text.count <= 200,
              text.unicodeScalars.allSatisfy({ $0.isASCII && $0.value >= 32 }) else { throw SolverTrouble.odd("no line of text", in: "fen") }
        return text
    }

    /// How that move is made on the screen.
    func gestures(_ move: BoardMove) throws -> [BoardGesture] {
        let json = world.functions.contains(.act) ? try world.call(.act, [move.json], within: Self.ruleTime, isOver: isOver) ?? "" : move.json
        let gestures = (try? JSONSerialization.jsonObject(with: Data(json.utf8), options: .fragmentsAllowed)).flatMap(BoardGesture.list) ?? []
        guard !gestures.isEmpty, gestures.count <= 200 else { throw SolverTrouble.odd("nothing that can be done: \(String(json.prefix(60)))", in: "act") }
        return gestures
    }

    private static func json(_ value: Any) -> String? {
        (try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .sortedKeys])).map { String(decoding: $0, as: UTF8.self) }
    }
}

/// One thing that a hand does for a move.
enum BoardGesture: Equatable, Sendable {
    case click(BoardCell)
    /// From one cell to another: two clicks, or a drag where the board wants that.
    case carry(BoardCell, to: BoardCell)
    case key(String)
    case type(String)
    /// A pixel of Claude's picture, as a number beside the board.
    case point(x: Int, y: Int)
    /// The thing with that name, in a choice that comes up.
    case pick(String)

    /// [2,3], [[2,3],[4,4]], {key:"left"}, or a list of these. Nil if any of it makes no sense.
    static func list(_ value: Any) -> [BoardGesture]? {
        if let one = one(value) { return [one] }
        guard let all = value as? [Any], !all.isEmpty else { return nil }
        let gestures = all.compactMap(one)
        guard gestures.count == all.count else { return nil }
        return gestures
    }

    private static func one(_ value: Any) -> BoardGesture? {
        if let numbers = value as? [NSNumber] {
            let numbers = numbers.map(\.intValue)
            guard numbers.allSatisfy({ (0..<40).contains($0) }) else { return nil }
            if numbers.count == 2 { return .click(BoardCell(row: numbers[0], column: numbers[1])) }
            return numbers.count == 4 ? .carry(BoardCell(row: numbers[0], column: numbers[1]), to: BoardCell(row: numbers[2], column: numbers[3])) : nil
        }
        guard let fact = value as? [String: Any] else { return nil }
        if let key = fact["key"] as? String, !key.isEmpty { return .key(key) }
        if let text = fact["type"].map({ "\($0)" }), !text.isEmpty, text.count <= 60 { return .type(text) }
        if let name = fact["pick"].map({ "\($0)" }), !name.isEmpty { return .pick(name) }
        guard let x = fact["x"] as? NSNumber, let y = fact["y"] as? NSNumber else { return nil }
        return .point(x: x.intValue, y: y.intValue)
    }
}
