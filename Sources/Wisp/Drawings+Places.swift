import AppKit
import WispCanvas

/// Where the boards are on the desktop: clear of what the answer is about, of each other and of Wisp's panel.
extension Drawings {
    /// The place for a new board. Related boards stay open, so old ones only go when there are many and nothing else is free.
    func opening(for size: CGSize, upTo reserve: CGSize) -> CGRect? {
        if let place = placeAfterSheets(for: size) { return place }
        let text = sheetsBefore.map(\.id)
        while placement().clearOpening(for: size, upTo: reserve) == nil {
            let loose = boards.filter { !$0.isPinned && !text.contains($0.id) && !isAside($0) }
            guard loose.count >= Layout.boardsThatStay else { break }
            boards = boards.filter { $0.id != loose[0].id }
        }
        return placement().opening(for: size, upTo: reserve)
    }

    /// Moves boards aside when something new on the screen turns out to be under them.
    func makeWay() {
        for board in boards where !board.isHandPlaced && !board.isPinned {
            let frame = placement(for: board.id).resized(board.frame, to: board.frame.size, isHandPlaced: false, mayLeave: true)
            if frame != board.frame { replace(board.at(frame, byHand: false)) }
        }
    }

    /// The color in which a small ring and a label can be seen there.
    func tint(at place: CGPoint) -> MarkTint {
        guard let screen = screens.first(where: { NSMouseInRect(place, $0.displayFrame, false) }), let texture = screen.texture else { return .coral }
        return texture.tint(around: CGPoint(x: place.x - screen.displayFrame.minX, y: screen.displayFrame.maxY - place.y))
    }

    func placement() -> BoardPlacement { placement(for: answer.boardID) }

    func placement(for id: OpenBoard.ID?, at place: CGPoint? = nil) -> BoardPlacement {
        let pointer = place ?? answer.pointer
        let all = displays()
        let home = all.filter { NSMouseInRect(pointer, $0.frame, false) }
        // A board that the user points at to ask about it stays under the pointer.
        let isPointedAt = id.map(answer.underPointer.contains) ?? false
        let aroundPointer = isPointedAt ? [] : [CGRect(center: CGRect(origin: pointer, size: .zero), size: Layout.pointerArea)]
        let others = boards.filter { $0.id != id }.map(\.frame)
        return BoardPlacement(
            displays: home + all.filter { !home.contains($0) },
            keepClear: allMarked.flatMap(\.markedAreas) + answer.pointedAt + others + aroundPointer + windowFrames + [handover.slip, answer.rest, waitingPlace()].compactMap { $0 },
            busy: { [screens] area in screens.filter { $0.displayFrame.intersects(area) }.reduce(0) { $0 + $1.words(in: area) } }
        )
    }

    /// Marks on a display that is gone or was moved go with it, and boards come back into view.
    func displaysChanged() {
        handover.takeAway()
        let all = displays()
        guard !all.isEmpty else { return }
        let frames = all.map(\.frame)
        screens = screens.map { frames.contains($0.displayFrame) ? $0 : $0.cleared() }
        keeper.displaysChanged(to: frames)
        let placement = placement()
        func inView(_ board: OpenBoard) -> OpenBoard {
            let isInView = frames.contains { $0.intersection(board.frame).area > board.frame.area / 2 }
            return isInView ? board : board.at(placement.resized(board.frame, to: board.frame.size, isHandPlaced: true), byHand: false)
        }
        boards = boards.map(inView)
        answer.before = answer.before?.map(inView)
    }
}
