import CoreGraphics

/// Adds to a board that somebody is already reading. While a reply streams in, `SheetLayout` may move and scale what is there to
/// make the best of the room. Here everything that is there keeps its place and its size, and only what is new finds a place.
public extension LaidOutSheet {
    /// - Parameters:
    ///   - fresh: How the longer board would be laid out from nothing.
    ///   - size: How large the paper can get.
    /// - Returns: Nil when the rest has no room, or none that leaves the old part alone.
    func continued(with board: LiveBoard, as fresh: LaidOutSheet, upTo size: CGSize) -> LaidOutSheet? {
        if case .plane = fresh { return nil }  // one picture, which another vector draws anew
        if case let .lines(old) = self, case let .lines(new) = fresh { return old.continued(with: new.board, upTo: size).map { .lines($0) } }
        let sheet = lined(up: fresh)
        guard sheet.size.width <= size.width, sheet.size.height <= size.height, sheet.keepsPlaces(of: self) else { return nil }
        return sheet
    }

    /// The same for a flow or a tree that would have to be arranged anew: what is new goes under the rest, and its lines go around that. It looks less
    /// tidy, so it is only for a board that somebody watches while it fills.
    func extended(with board: LiveBoard, upTo size: CGSize) -> LaidOutSheet? {
        guard case let .ink(old) = self, board.math.kind == nil else { return nil }
        return old.continued(with: LabelVoice.united(board.ink), upTo: size).map { .ink($0) }
    }

    /// The sheet of a board that goes on later. Its reasons stand further to the right, so that longer lines fit beside them and
    /// the column can stay where it is.
    func leavingRoom(on width: CGFloat) -> LaidOutSheet {
        guard case let .lines(board) = self else { return self }
        return .lines(board.leavingRoom(on: width))
    }

    /// A wide object under a narrow one pushes a whole diagram aside. Seen from the old objects, only the paper has moved.
    private func lined(up fresh: LaidOutSheet) -> LaidOutSheet {
        guard case let .diagram(old) = self, case let .diagram(new) = fresh else { return fresh }
        return .diagram(new.linedUp(with: old))
    }

    /// Whether everything on the old sheet is on this one, at the same place and in the same size. A highlight may move on.
    internal func keepsPlaces(of old: LaidOutSheet) -> Bool {
        let frames = Dictionary(content.map { ($0.key, $0.frame) }, uniquingKeysWith: { first, _ in first })
        return old.content.allSatisfy { element in frames[element.key].map { $0.isClose(to: element.frame) } ?? false }
    }

    internal var content: [InkElement] {
        let elements = switch self {
        case let .ink(board): board.elements(.light)
        case let .lines(board): board.elements(.light)
        case let .diagram(board): board.elements(.light)
        case .plane: [InkElement]()  // never continued
        case let .text(board): board.elements(.light)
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

private extension LaidOutDiagram {
    /// What is left of the margin when a new object reaches into it.
    static let narrowestMargin: CGFloat = 10

    /// This diagram with its first object where the old one had it, or unchanged when something would then hang over the paper.
    func linedUp(with old: LaidOutDiagram) -> LaidOutDiagram {
        guard let first = old.objects.first, let same = objects.first(where: { $0.id == first.id }) else { return self }
        let offset = CGPoint(x: first.frame.midX - same.frame.midX, y: first.frame.midY - same.frame.midY)
        let content = contentBounds.offsetBy(dx: offset.x, dy: offset.y)
        guard content.minX >= Self.narrowestMargin, content.minY >= min(contentBounds.minY, old.contentBounds.minY) - 0.5 else { return self }
        let sheet = CGSize(width: size.width + max(offset.x, 0), height: size.height + max(offset.y, 0))
        return moved(zoom: 1, by: offset, onto: sheet)
    }
}
