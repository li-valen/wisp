import Foundation
import WispHandsCore

/// The solver of a game in which something falls: where a piece may come to rest, best first, and what the board is after that. What it says is checked by what
/// holds for anything that falls: it stays the same piece, it needs room, and it lies on something.
struct FallingRules {
    /// The most that it may think about one piece, on the mean. A single one may take longer before anybody gives up.
    static let thinking = 0.05, longest = 0.5
    /// So many pieces it plays on paper, and so many have to find a place.
    private static let onPaper = 120, least = 40, paperTime = 6.0

    let rules: SolverRules
    /// Every piece that its tests have.
    let shapes: [FallingPiece.Shape]

    init(_ rules: SolverRules) {
        self.rules = rules
        shapes = rules.world.tests.compactMap { BoardState(json: $0).flatMap(Self.piece)?.shape }
    }

    static func piece(of state: BoardState) -> FallingPiece? { FallingPiece(facts: state.facts["p"]) }

    /// Whether these tests are about something that falls.
    static func isMeant(_ world: SolverWorld) -> Bool { world.tests.contains { BoardState(json: $0).flatMap(piece) != nil } }

    /// The places that it likes, the best one first. A first one that nothing could come to rest in is a mistake in the solver.
    func places(for piece: FallingPiece, on pile: FallingPile, next: FallingPiece.Shape? = nil) throws -> [FallingPiece] {
        guard let state = pile.state(piece, next: next) else { return [] }
        let moves = try rules.solve(state, within: Self.longest)
        let places = moves.compactMap { FallingPiece(facts: try? JSONSerialization.jsonObject(with: Data($0.json.utf8))) }
        guard places.count == moves.count else { throw SolverTrouble.odd("a place has to be a list of cells [r,c]", in: "solve") }
        if let first = places.first, let wrong = Self.mistake(first, piece, pile) { throw SolverTrouble.odd("\(wrong): \(first.facts) for the piece \(piece.facts) on \(state.text)", in: "solve") }
        return places.filter { Self.mistake($0, piece, pile) == nil }
    }

    private static func mistake(_ place: FallingPiece, _ piece: FallingPiece, _ pile: FallingPile) -> String? {
        if place.shape.parts != piece.shape.parts { return "a place with other cells than the piece has" }
        if !pile.hasRoom(for: place) { return "a place that is not free" }
        return pile.hasRoom(for: place.by(1)) ? "a place in the air, with nothing below it" : nil
    }

    /// The pile once it lies there.
    func after(_ place: FallingPiece, on pile: FallingPile) throws -> FallingPile {
        guard let state = pile.state(place, next: nil), let next = try rules.after(state, BoardMove(json: Self.json(place))) else {
            throw SolverTrouble.breaksRules(move: "\(place.facts)", number: 1, from: BoardState.text(pile.names))
        }
        return FallingPile(next)
    }

    private static func json(_ place: FallingPiece) -> String {
        (try? JSONSerialization.data(withJSONObject: place.facts)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
    }

    // MARK: - On paper

    /// Plays from an empty board with the pieces of the tests, as chance would give them. Throws what is wrong.
    func passes() throws {
        guard let first = rules.world.tests.lazy.compactMap({ BoardState(json: $0) }).first, !shapes.isEmpty else { throw SolverTrouble.odd("no test has a piece p", in: "tests") }
        var (pile, dice, time) = (FallingPile(rows: first.rows, columns: first.columns), 7, 0.0)
        for number in 0..<Self.onPaper {
            dice = (dice * 48_271 + 11) % 2_147_483_647
            let shape = shapes[number < shapes.count ? number : dice % shapes.count], width = (shape.cells.keys.map(\.column).max() ?? 0) + 1
            guard let piece = shape.at(0, (pile.columns - width) / 2) else { continue }
            let begin = DispatchTime.now().uptimeNanoseconds
            let place = pile.hasRoom(for: piece) ? try places(for: piece, on: pile).first { FallingWay.isOpen(from: piece, to: $0, on: pile) } : nil
            time += Double(DispatchTime.now().uptimeNanoseconds - begin) / 1e9
            guard let place else {
                if number >= Self.least { return }
                throw SolverTrouble.odd("on paper it was over after \(number) pieces, at \(BoardState.text(pile.names))", in: "solve")
            }
            pile = try after(place, on: pile)
            if number >= 10, time / Double(number) > Self.thinking * 2 { throw SolverTrouble.odd("it takes \(Int(time / Double(number) * 1_000)) ms for a piece, and 50 is the most", in: "solve") }
            if time > Self.paperTime { return }
        }
    }
}

/// Whether a piece gets from here to there: turned and moved to the side at the height where it is, and then straight down.
enum FallingWay {
    /// - Parameter falls: So many rows it comes down until it is over its place.
    static func isOpen(from piece: FallingPiece, to place: FallingPiece, on pile: FallingPile, falls: Int = 0) -> Bool {
        let shape = place.shape, columns = place.column < piece.column ? place.column...piece.column : piece.column...place.column
        for down in 0...max(falls, 0) {
            let row = piece.row + down
            guard row <= place.row else { return false }
            for column in down == 0 || down == falls ? columns : place.column...place.column {
                // A turn at the edge pushes it inwards, so only the part of the way counts that is on the board.
                guard let there = shape.at(row, column), there.right < pile.columns else { continue }
                if !pile.hasRoom(for: there) { return false }
            }
        }
        return (piece.row + max(falls, 0)...place.row).allSatisfy { row in shape.at(row, place.column).map(pile.hasRoom) ?? false }
    }
}
