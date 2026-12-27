import CoreGraphics

/// Adds to a board that somebody is already reading. While a reply streams in, `SheetLayout` may move and scale what is there to
/// make the best of the room. Here everything that is there keeps its place and its size, and only what is new finds a place.
public extension LaidOutSheet {
    /// - Parameters:
    ///   - fresh: How the longer board would be laid out from nothing.
    ///   - size: How large the paper can get.
    /// - Returns: Nil when the rest has no room, or none that leaves the old part alone.
    func continued(with board: LiveBoard, as fresh: LaidOutSheet, upTo size: CGSize) -> LaidOutSheet? {
        if case let .lines(old) = self, case let .lines(new) = fresh { return old.continued(with: new.board, upTo: size).map { .lines($0) } }
        guard fresh.size.width <= size.width, fresh.size.height <= size.height, fresh.keepsPlaces(of: self) else { return nil }
        return fresh
    }

    /// Whether everything on the old sheet is on this one, at the same place and in the same size. A highlight may move on.
    internal func keepsPlaces(of old: LaidOutSheet) -> Bool {
        let frames = Dictionary(content.map { ($0.key, $0.frame) }, uniquingKeysWith: { first, _ in first })
        return old.content.allSatisfy { element in frames[element.key].map { $0.isClose(to: element.frame) } ?? false }
    }

    private var content: [InkElement] {
        let elements = switch self {
        case let .ink(board): board.elements(.light)
        case let .lines(board): board.elements(.light)
        case let .diagram(board): board.elements(.light)
        }
        return elements.filter { element in
            switch element.key {
            // The title is as wide as its paper, and an axis as long as what stands along it. Neither moves.
            case .title, .axis, .focusWash, .focusRing, .guess, .outline: false
            default: true
            }
        }
    }
}

private extension CGRect {
    /// To half a point, which nobody can see.
    func isClose(to other: CGRect) -> Bool {
        [minX - other.minX, minY - other.minY, maxX - other.maxX, maxY - other.maxY].allSatisfy { abs($0) <= 0.5 }
    }
}
