import LiveWatchCore
import WispHandsCore

/// What is going on with the piece at hand.
struct Steering {
    /// Keys that are out and that no picture has shown yet.
    struct Sent {
        let from: FallingPiece, at: Double
        /// Where it has to be then. Nil if nobody knows yet what a turn makes of it.
        let shape: FallingPiece.Shape?, column: Int
    }

    var place: FallingPiece?, sent: Sent?
    /// Places that it did not get to.
    var given: [FallingPiece] = []
    var misses = 0, isDropping = false, dropped = 0.0, presses = 0
}

// The hands: every key is only believed once a picture shows it, and before the drop, which nothing can take back, the piece has to be over its place.
extension FallingPlay {
    private static let mostMisses = 4
    /// A second drop for a piece that lies already would send the next one down, so this key is not soon taken for lost.
    private static let dropPatience = 0.3, lyingPatience = 1.0

    func steers(_ piece: FallingPiece) throws {
        if steering.isDropping { return try dropsOn(piece) }
        if let sent = steering.sent, try !hasArrived(piece, sent) { return }
        steering.sent = nil
        for _ in 0..<12 {
            let place = try steering.place.flatMap { isOpen($0, for: piece) ? $0 : nil } ?? choose(for: piece)
            steering.place = place
            if place.shape == piece.shape, place.column == piece.column { return try drops(piece) }
            guard place.shape != piece.shape else { return try send(piece, turns: 0, across: place.column - piece.column, to: place.shape, place.column) }
            switch turns.way(from: piece.shape, to: place.shape) {
            case let .known(presses, across): return try send(piece, turns: presses, across: place.column - piece.column - across, to: place.shape, place.column)
            case .unknown: return try send(piece, turns: 1, across: 0, to: nil, piece.column)
            case .never: giveUp(place)
            }
        }
        try drops(piece)
    }

    private func giveUp(_ place: FallingPiece) { (steering.given, steering.place, steering.misses) = (steering.given + [place], nil, 0) }

    /// Whether what the keys had to do can be seen, or enough time has gone by to see that one was lost.
    private func hasArrived(_ piece: FallingPiece, _ sent: Steering.Sent) throws -> Bool {
        let hasTurned = sent.shape == nil && piece.shape != sent.from.shape
        if hasTurned { turns = turns.learning(sent.from, piece, columns: grid.columns) }
        if hasTurned || piece.shape == sent.shape && piece.column == sent.column {
            pace = pace.answered(in: max(0, picture.at - sent.at))
            return true
        }
        guard reflex.now > sent.at + pace.patience else { return false }
        steering.misses += 1
        pace = pace.slower
        if steering.misses >= Self.mostMisses, let place = steering.place { giveUp(place) }
        return true
    }

    // MARK: - Where to

    private func choose(for piece: FallingPiece) throws -> FallingPiece {
        let all = try places(for: piece)
        // If it cannot get anywhere it falls as it is.
        return all.first { isOpen($0, for: piece) } ?? pile.landing(of: piece)
    }

    /// Once a game runs nobody can write another solver in time, so where it fails the piece falls as it is. Again and again that is no game any more.
    private func places(for piece: FallingPiece) throws -> [FallingPiece] {
        do { return try rules.places(for: piece, on: pile, next: next) } catch let trouble as SolverTrouble where trouble != .stopped && pieces > 0 && troubles < Self.mostMisses {
            troubles += 1
            return []
        }
    }

    /// Whether it gets there, with what it falls until the keys are pressed.
    private func isOpen(_ place: FallingPiece, for piece: FallingPiece) -> Bool {
        if steering.given.contains(place) { return false }
        let way = turns.way(from: piece.shape, to: place.shape)
        if way == .never || keys[.turn] == nil && place.shape != piece.shape { return false }
        var (presses, across) = (2, 0)
        if case let .known(number, aside) = way { (presses, across) = (number, aside) }
        let count = presses + abs(place.column - piece.column - across)
        return FallingWay.isOpen(from: piece, to: place, on: pile, falls: count == 0 ? 0 : pace.falls(during: count))
    }

    // MARK: - Keys

    private func send(_ piece: FallingPiece, turns: Int, across: Int, to shape: FallingPiece.Shape?, _ column: Int) throws {
        let deeds = [FallingKeys.Deed](repeating: .turn, count: turns) + [FallingKeys.Deed](repeating: across < 0 ? .left : .right, count: abs(across))
        self.turns.presses += turns
        try press(deeds)
        steering.sent = Steering.Sent(from: piece, at: reflex.now, shape: shape, column: column)
    }

    private func press(_ deeds: [FallingKeys.Deed]) throws {
        let rested = reflex.rested
        for (index, deed) in deeds.enumerated() {
            if index > 0 { reflex.parts.clock.sleep(until: reflex.now + pace.gap) }
            guard let key = keys[deed] else { continue }
            try reflex.check()
            // They have talked meanwhile, and the piece is elsewhere by now.
            guard reflex.rested == rested else { return }
            try reflex.parts.hands.press(key, held: deed == .drop && !isSoft ? pace.dropHold : pace.hold)
            reflex.acted()
        }
    }

    // MARK: - Down

    private func drops(_ piece: FallingPiece) throws {
        (steering.isDropping, steering.dropped, steering.presses) = (true, reflex.now, 0)
        // Some pages show it a moment later than the piece before it.
        next = preview ?? next
        guard keys[.drop] != nil else { return }
        // A key that only goes a little faster goes as often as there are rows, and the last of it lets the piece lie.
        let rows = isSoft ? min(pile.landing(of: piece).row - piece.row + 1, 24) : 1
        (steering.sent, steering.presses) = (Steering.Sent(from: piece, at: reflex.now, shape: nil, column: piece.column), rows)
        try press([FallingKeys.Deed](repeating: .drop, count: max(rows, 1)))
        steering.dropped = reflex.now
    }

    /// It still falls although it was dropped: the key was lost, or it is one that only goes faster.
    private func dropsOn(_ piece: FallingPiece) throws {
        guard keys[.drop] != nil, let sent = steering.sent, reflex.now > steering.dropped + patience(for: piece) else { return }
        let rows = piece.row - sent.from.row, byItself = Int(((reflex.now - sent.at) / pace.row).rounded(.up))
        if steering.presses == 1, rows > 0 { softly += rows > byItself || pace.row > 0.3 ? 1 : 0 }
        if piece.column == steering.place?.column ?? piece.column { return try drops(piece) }
        // It went aside after all, by a key that came late.
        (steering.isDropping, steering.sent) = (false, nil)
        try steers(piece)
    }

    /// Where it lies it only has to stay, and the next one may come at any moment.
    private func patience(for piece: FallingPiece) -> Double {
        if isSoft { return pace.patience }
        return pile.landing(of: piece) == piece ? Self.lyingPatience : max(pace.patience, Self.dropPatience)
    }

    /// Three times in a row one press has only brought it a little farther down.
    var isSoft: Bool { softly >= 3 }
}
