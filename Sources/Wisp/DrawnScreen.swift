import Foundation
import WispCanvas
import WispCore
import WispSketch
import WispVisuals

/// The marks on one screen, in the pixels of the picture Claude got of it.
struct DrawnScreen: Equatable, Identifiable {
    /// The number Claude knows this screen by, from 1.
    let id: Int
    let displayFrame: CGRect
    let picture: PixelSize
    var marks: [DrawCommand] = []
    /// Spotlights, brackets and enlarged parts, and the sheet with their ink once it is worked out. See Drawings+Notes.swift.
    var notes: [ScreenNote] = []
    var noteSheet: ScreenSheet?
    /// Where there is something to read, so that labels stay off it. Nil until the picture was looked at.
    var texture: ScreenTexture?

    var hasMarks: Bool { !marks.isEmpty || !notes.isEmpty }

    func adding(_ mark: DrawCommand) -> DrawnScreen { changed { $0.marks += [mark] } }
    func adding(_ note: ScreenNote) -> DrawnScreen { changed { $0.notes += [note] } }
    func with(noteSheet: ScreenSheet) -> DrawnScreen { changed { $0.noteSheet = noteSheet } }
    func with(texture: ScreenTexture?) -> DrawnScreen { changed { $0.texture = texture } }
    func cleared() -> DrawnScreen { changed { ($0.marks, $0.notes, $0.noteSheet) = ([], [], nil) } }

    private func changed(_ change: (inout DrawnScreen) -> Void) -> DrawnScreen {
        var screen = self
        change(&screen)
        return screen
    }

    /// Where the marks are on the desktop, each with some room for its label.
    var markedAreas: [CGRect] { (marks + notes.map(\.frame)).compactMap(area) + (noteSheet?.zones.map(onDesktop) ?? []) }

    /// From points of the screen, whose origin is at its top left corner.
    private func onDesktop(_ zone: CGRect) -> CGRect {
        CGRect(x: displayFrame.minX + zone.minX, y: displayFrame.maxY - zone.maxY, width: zone.width, height: zone.height)
    }

    static let labelRoom: CGFloat = 36

    /// Nil for a command that draws nothing on a screen.
    func area(of mark: DrawCommand) -> CGRect? {
        let labelRoom = Self.labelRoom
        return pixels(of: mark).map { pixels in
            let corners = [pixels.origin, CGPoint(x: pixels.maxX, y: pixels.maxY)].map { corner in
                CoordinateMapper.globalPoint(x: corner.x, y: corner.y, image: picture, displayFrame: displayFrame)
            }
            return CGRect(
                x: corners[0].x, y: corners[1].y, width: corners[1].x - corners[0].x, height: corners[0].y - corners[1].y
            ).insetBy(dx: -labelRoom, dy: -labelRoom)
        }
    }

    private func pixels(of mark: DrawCommand) -> CGRect? {
        switch mark {
        case let .circle(around, _, _), let .box(around, _, _): return around
        case let .underline(at, width, _, _): return CGRect(x: at.x, y: at.y, width: width, height: 0)
        case let .point(at, _, _), let .step(_, at, _, _): return CGRect(origin: at, size: .zero)
        case let .arrow(from, to, _, _):
            return CGRect(x: min(from.x, to.x), y: min(from.y, to.y), width: abs(to.x - from.x), height: abs(to.y - from.y))
        case .board, .node, .edge, .group, .bar, .dot, .axis, .col, .item, .focus, .clear: return nil
        }
    }
}

extension [DrawnScreen] {
    var hasMarks: Bool { contains(where: \.hasMarks) }

    /// Without the marks on the screen that has this place.
    func cleared(at place: CGPoint) -> [DrawnScreen] { map { NSMouseInRect(place, $0.displayFrame, false) ? $0.cleared() : $0 } }
}

/// A board in its window.
struct OpenBoard: Equatable, Identifiable {
    let id: UUID
    let board: LiveVisual
    let laidOut: LaidOutVisual
    /// The size of its sheet. It only ever grows, and only when something new has no room.
    let paper: CGSize
    /// What it is laid out for, for as long as it is open.
    let room: BoardRoom
    /// Its window, in AppKit global coordinates.
    let frame: CGRect
    /// A pinned board stays until it is closed.
    var isPinned = false
    /// The user moved it, so it is not moved out of the way any more.
    var isHandPlaced = false
    /// Lines of math that Claude sent for it and that could not be read.
    var lostLines = 0
    /// The board whose text goes on on this one, see `ContinuedText`.
    var continues: UUID?
    /// A plane that is only seen at its end, because it may not move by itself or was stopped.
    var isAtRest = false
    /// What was said when it was drawn or changed last, for a film of it. Never written to a file.
    var words = ""

    func showing(_ board: LiveVisual, _ laidOut: LaidOutVisual, paper: CGSize, in frame: CGRect) -> OpenBoard {
        OpenBoard(
            id: id, board: board, laidOut: laidOut, paper: paper, room: room, frame: frame, isPinned: isPinned, isHandPlaced: isHandPlaced,
            lostLines: lostLines, continues: continues, isAtRest: isAtRest, words: words
        )
    }

    func at(_ frame: CGRect, byHand: Bool) -> OpenBoard {
        OpenBoard(
            id: id, board: board, laidOut: laidOut, paper: paper, room: room, frame: frame, isPinned: isPinned,
            isHandPlaced: isHandPlaced || byHand, lostLines: lostLines, continues: continues, isAtRest: isAtRest, words: words
        )
    }

    func pinned(_ isPinned: Bool) -> OpenBoard {
        OpenBoard(
            id: id, board: board, laidOut: laidOut, paper: paper, room: room, frame: frame, isPinned: isPinned, isHandPlaced: isHandPlaced,
            lostLines: lostLines, continues: continues, isAtRest: isAtRest, words: words
        )
    }

    func missing(_ lines: Int) -> OpenBoard {
        var board = self
        board.lostLines = lines
        return board
    }

    func saying(_ words: String) -> OpenBoard {
        var board = self
        board.words = words
        return board
    }

    func resting(_ isAtRest: Bool) -> OpenBoard {
        var board = self
        board.isAtRest = isAtRest
        return board
    }

    func continuing(_ other: UUID?) -> OpenBoard {
        var board = self
        board.continues = other
        return board
    }
}

extension Board {
    /// Whether there is more than a title.
    var hasContent: Bool { !(nodes.isEmpty && bars.isEmpty && dots.isEmpty && columns.isEmpty) }
}

extension LiveBoard {
    /// Whether there is something on it that a `MathBoard` holds, which can also be text.
    var hasMath: Bool { !(math.lines.isEmpty && math.objects.isEmpty && math.plane.matrix == nil && math.page.isEmpty) }
    var hasContent: Bool { ink.hasContent || hasMath }
}

extension LaidOutSheet {
    /// The whole board, with everything where it was while it grew. Math is never a guess, so nothing of it has to go.
    func finished() -> LaidOutSheet {
        if case let .ink(board) = self { .ink(board.finished()) } else { growing() }
    }
}
