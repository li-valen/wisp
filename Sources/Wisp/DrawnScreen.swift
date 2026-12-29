import Foundation
import WispCanvas
import WispCore
import WispVisuals

/// The marks on one screen, in the pixels of the picture Claude got of it.
struct DrawnScreen: Equatable, Identifiable {
    /// The number Claude knows this screen by, from 1.
    let id: Int
    let displayFrame: CGRect
    let picture: PixelSize
    var marks: [DrawCommand] = []
    /// Where there is something to read, so that labels stay off it. Nil until the picture was looked at.
    var texture: ScreenTexture?
    /// The marks of one answer on this screen, whoever holds them and for however long.
    var layer = UUID()
    /// What was there before the first of them, in points from the top left corner. It never changes, or their labels would move.
    var taken: [CGRect] = []
    /// Where windows were that have moved away since the picture was taken. Nothing more is marked there.
    var lostGround: [CGRect] = []
    /// The places in `marks` of those that are not shown any more. The labels of the others keep clear of them, so they stay in the list.
    private(set) var erased: Set<Int> = []
    /// Those on something that stays where it is when its window is scrolled.
    private(set) var fixed: Set<Int> = []
    /// Those that are right on a button or a row, as the app that shows it says.
    private(set) var controls: Set<Int> = []
    /// When each of the marks comes and goes, in the same order. Empty while nobody talks along: then all of them are simply there.
    private(set) var cues: [MarkCue] = []
    /// Marks that are more than a line, by their place in `marks`: spotlights, brackets and enlarged parts. See Drawings+Notes.swift.
    var notes: [Int: DrawnNote] = [:]

    /// Whether there is anything to see.
    var hasMarks: Bool { erased.count < marks.count }
    /// Those that are not erased, by their place in `marks`.
    var left: Set<Int> { Set(marks.indices).subtracting(erased) }
    var shown: [DrawCommand] { marks.indices.filter(left.contains).map { marks[$0] } }
    /// Whether scrolling or another page in the window moves nothing of it.
    var isFixed: Bool { left.isSubset(of: fixed) }

    func adding(_ mark: DrawCommand, isFixed: Bool = false, isControl: Bool = false, cue: MarkCue? = nil, note: DrawnNote? = nil) -> DrawnScreen {
        var next = with(marks: marks + [mark], texture: texture)
        if isFixed { next.fixed.insert(marks.count) }
        if isControl { next.controls.insert(marks.count) }
        if let cue { next.cues += [cue] }
        next.notes[marks.count] = note
        return next
    }
    /// Another mark at this place in the list. Only before anybody has seen the one that is there.
    func replacing(_ index: Int, with mark: DrawCommand) -> DrawnScreen {
        with(marks: marks.enumerated().map { $0.offset == index ? mark : $0.element }, texture: texture)
    }
    func with(cues: [MarkCue]) -> DrawnScreen {
        var next = self
        next.cues = cues
        return next
    }
    func avoiding(_ taken: [CGRect]) -> DrawnScreen {
        var next = self
        next.taken = taken
        return next
    }
    /// Without the marks at these places. The others do not move.
    func erasing(_ places: Set<Int>) -> DrawnScreen {
        guard !places.isDisjoint(with: left) else { return self }
        var next = self
        next.erased.formUnion(places.intersection(marks.indices))
        return next.hasMarks ? next : cleared()
    }
    func losing(_ ground: [CGRect]) -> DrawnScreen {
        var next = self
        next.lostGround += ground
        return next
    }
    func with(texture: ScreenTexture?) -> DrawnScreen { with(marks: marks, texture: texture) }
    /// What is marked on it from then on is a layer of its own.
    func cleared() -> DrawnScreen {
        guard !marks.isEmpty else { return self }
        var next = with(marks: [], texture: texture)
        (next.layer, next.taken, next.erased, next.fixed, next.controls, next.cues, next.notes) = (UUID(), [], [], [], [], [], [:])
        return next
    }

    private func with(marks: [DrawCommand], texture: ScreenTexture?) -> DrawnScreen {
        var next = self
        (next.marks, next.texture) = (marks, texture)
        return next
    }

    /// Where the marks are on the desktop, each with some room for its label.
    var markedAreas: [CGRect] { shown.compactMap(area) + noteAreas }
    /// The same without that room, but with what a line goes past its place.
    var lineAreas: [CGRect] {
        let room = Self.labelRoom - Self.lineReach
        return shown.compactMap(area).map { $0.insetBy(dx: room, dy: room) } + noteAreas
    }
    private var noteAreas: [CGRect] { left.compactMap { notes[$0]?.sheet }.flatMap(\.zones).map(fromCorner) }

    /// From points of the screen, whose origin is at its top left corner.
    func fromCorner(_ place: CGPoint) -> CGPoint { CGPoint(x: displayFrame.minX + place.x, y: displayFrame.maxY - place.y) }
    func fromCorner(_ zone: CGRect) -> CGRect {
        CGRect(x: displayFrame.minX + zone.minX, y: displayFrame.maxY - zone.maxY, width: zone.width, height: zone.height)
    }

    static let labelRoom: CGFloat = 36
    private static let lineReach: CGFloat = 10

    /// How much there is to read in a part of the desktop. Zero until the picture was looked at.
    func words(in area: CGRect) -> CGFloat {
        texture?.edges(in: CGRect(x: area.minX - displayFrame.minX, y: displayFrame.maxY - area.maxY, width: area.width, height: area.height)) ?? 0
    }

    /// The marks under which something else stands in a newer picture of this screen. None as long as nobody has looked at the one they were made for.
    func moved(in newer: ScreenTexture) -> Set<Int> {
        guard let texture else { return [] }
        return left.filter { index in
            guard let area = area(of: marks[index])?.insetBy(dx: Self.labelRoom - Self.lineReach, dy: Self.labelRoom - Self.lineReach) else { return false }
            return !texture.isSame(as: newer, in: CGRect(x: area.minX - displayFrame.minX, y: displayFrame.maxY - area.maxY, width: area.width, height: area.height))
        }
    }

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
        case let .circle(around, _, _), let .box(around, _, _), let .marker(around, _, _): return around
        case let .pen(places, _, _): return places.map { CGRect(origin: $0, size: .zero) }.reduce(.null) { $0.union($1) }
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
    private(set) var board: LiveVisual
    private(set) var laidOut: LaidOutVisual
    /// The size of its sheet. It only ever grows, and only when something new has no room.
    private(set) var paper: CGSize
    /// What it is laid out for, for as long as it is open.
    let room: BoardRoom
    /// Its window, in AppKit global coordinates.
    private(set) var frame: CGRect
    /// A pinned board stays until it is closed.
    private(set) var isPinned = false
    /// The user moved it, so it is not moved out of the way any more.
    private(set) var isHandPlaced = false
    /// Lines of math that Claude sent for it and that could not be read.
    private(set) var lostLines = 0
    /// The board whose text goes on on this one, see `ContinuedText`.
    private(set) var continues: UUID?
    /// A plane that is only seen at its end, because it may not move by itself or was stopped.
    private(set) var isAtRest = false
    /// What was said when it was drawn or changed last, for a film of it. Never written to a file.
    private(set) var words = ""
    /// What of it can be seen, while the rest waits for its words. Nil for all of it.
    private(set) var seen: LiveBoard?
    /// What was clicked on it, while the answer about that goes on.
    private(set) var asked: BoardPart?

    init(
        id: UUID, board: LiveVisual, laidOut: LaidOutVisual, paper: CGSize, room: BoardRoom, frame: CGRect, isPinned: Bool = false, isHandPlaced: Bool = false,
        lostLines: Int = 0, continues: UUID? = nil, seen: LiveBoard? = nil
    ) {
        (self.id, self.board, self.laidOut, self.paper, self.room, self.frame) = (id, board, laidOut, paper, room, frame)
        (self.isPinned, self.isHandPlaced, self.lostLines, self.continues, self.seen) = (isPinned, isHandPlaced, lostLines, continues, seen)
    }

    /// The part of the window that is paper. The buttons stand above it.
    var sheet: CGRect { CGRect(x: frame.maxX - paper.width, y: frame.minY, width: paper.width, height: paper.height) }
    /// What is on the paper now. Everything has its place already, also what cannot be seen yet.
    var shown: LaidOutVisual { seen.map(laidOut.showing) ?? laidOut }

    private func with(_ change: (inout OpenBoard) -> Void) -> OpenBoard {
        var next = self
        change(&next)
        return next
    }

    func showing(_ board: LiveVisual, _ laidOut: LaidOutVisual, paper: CGSize, in frame: CGRect) -> OpenBoard {
        with { ($0.board, $0.laidOut, $0.paper, $0.frame) = (board, laidOut, paper, frame) }
    }

    func at(_ frame: CGRect, byHand: Bool) -> OpenBoard { with { ($0.frame, $0.isHandPlaced) = (frame, isHandPlaced || byHand) } }
    func pinned(_ isPinned: Bool) -> OpenBoard { with { $0.isPinned = isPinned } }
    func missing(_ lines: Int) -> OpenBoard { with { $0.lostLines = lines } }
    func saying(_ words: String) -> OpenBoard { with { $0.words = words } }
    func resting(_ isAtRest: Bool) -> OpenBoard { with { $0.isAtRest = isAtRest } }
    func continuing(_ other: UUID?) -> OpenBoard { with { $0.continues = other } }
    func asking(about part: BoardPart?) -> OpenBoard { with { $0.asked = part } }
    func seeing(_ seen: LiveBoard?) -> OpenBoard { with { $0.seen = seen } }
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
