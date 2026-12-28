import CoreGraphics
import WispCanvas
import WispLinear
import WispPlots
import WispSketch
import WispVisuals

/// What the app asks of a board, whichever kind it is. A stage has none of what a sheet of the engine's holds, and the other way round.
extension LiveVisual {
    init(ink: Board) { self.init(sheet: LiveBoard(ink: ink)) }
    init(math: MathBoard) { self.init(sheet: LiveBoard(math: math)) }

    var ink: Board { sheet.ink }
    var math: MathBoard { sheet.math }
    var page: TextPage? { sheet.page }
    var latexKind: MathBoardKind? { sheet.latexKind }
    var isEmpty: Bool { stage == nil && sheet.isEmpty }
    var hasMath: Bool { sheet.hasMath }
    /// Whether there is more than a title. The view of a stage and its units are settled before anybody sees it, or its picture would jump.
    var hasContent: Bool { stage.map { $0.view != nil && !$0.things.isEmpty && !$0.isFrameOpen } ?? sheet.hasContent }

    func latex(hasReasons: Bool) -> MathBoardLaTeX? { sheet.latex(hasReasons: hasReasons) }
    func writing(_ page: TextPage) -> LiveVisual { LiveVisual(sheet: sheet.writing(page)) }

    /// Whether it says the same, with all of its names in the same places.
    func isLike(_ other: LiveVisual) -> Bool {
        guard let stage, let another = other.stage else { return self == other }
        return stage.looksLike(another)
    }

    /// The same board in an answer of which so much was said already. A step of a stage waits for the words before it.
    func after(_ words: String) -> LiveVisual { LiveVisual(sheet: sheet, stage: stage).applying(.speech(words)) }

    /// What could not be drawn on a stage, for Claude.
    var problems: [StageProblem] { stage.map { StageScene.problems(on: $0, painters: StageScene.painters(for:)) } ?? [] }
}

extension LaidOutVisual {
    /// The whole board, with everything where it was while it grew. A stage has its size from the start.
    func finished() -> LaidOutVisual { ofSheet { $0.finished() } }
    func growing() -> LaidOutVisual { ofSheet { $0.growing() } }
    func leavingRoom(on width: CGFloat) -> LaidOutVisual { ofSheet { $0.leavingRoom(on: width) } }
    func replaying(like last: LaidOutVisual) -> LaidOutVisual { ofSheet { $0.replaying(like: last.sheet) } }

    /// Only what has come of it so far, see `BoardTelling`. A stage goes by the voice itself.
    func showing(_ seen: LiveBoard) -> LaidOutVisual { ofSheet { $0.showing(seen) } }

    /// Wisp's plane, moving once more. Nil for every other board.
    var replayed: LaidOutVisual? { sheet?.replayed.map(LaidOutVisual.sheet) }

    func continued(with board: LiveVisual, as fresh: LaidOutVisual, upTo size: CGSize) -> LaidOutVisual? {
        guard let sheet, let fresh = fresh.sheet else { return nil }
        return sheet.continued(with: board.sheet, as: fresh, upTo: size).map(LaidOutVisual.sheet)
    }

    func extended(with board: LiveVisual, upTo size: CGSize) -> LaidOutVisual? { sheet?.extended(with: board.sheet, upTo: size).map(LaidOutVisual.sheet) }

    var sheet: LaidOutSheet? { if case let .sheet(sheet) = self { sheet } else { nil } }
    var scene: StageScene? { if case let .stage(scene) = self { scene } else { nil } }

    private func ofSheet(_ change: (LaidOutSheet) -> LaidOutSheet) -> LaidOutVisual { sheet.map { .sheet(change($0)) } ?? self }
}

extension StageScene {
    /// A stage as Wisp paints it, on the usual paper, or on less where a display has no room for that.
    init(_ stage: Stage, in room: CGSize) {
        let (reel, usual) = (Reel(stage), StageRoom.paper(for: stage.kind))
        let paper = CGSize(width: min(usual.width, room.width), height: min(usual.height, room.height))
        self.init(reel, paper: paper, painters: Self.painters(for: reel))
    }

    /// In their order. The first one that knows a thing draws it.
    static func painters(for reel: Reel) -> [any StagePainter] {
        let written = WrittenPainter(reel)
        return [written, SketchPainter(reel, drawn: { written.frame(of: $0, in: $1) }), PlotPainter(reel), LinearPainter()]
    }
}
