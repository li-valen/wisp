import SwiftUI
import WispCanvas
import WispPlayer
import WispSketch
import WispVisuals

/// A board as it is on the screen: the sheet of paper, with a row of small buttons above its corner.
struct BoardCard: View {
    let laidOut: LaidOutVisual
    /// The sheet, which can be larger than what is on it so far. It does not change while the board fills.
    let paper: CGSize
    let isPinned: Bool
    /// Whether there is math on it that can be copied as LaTeX.
    var hasLaTeX = false
    /// What plays on a stage. Nil for any other board, and for a still picture of one.
    var player: StagePlayer?
    /// A movement is over in a moment, often before anybody looks. So it is offered again, unless nothing is to move at all.
    var canPlay = true
    var film: BoardFilm?
    var onReplay: () -> Void = {}
    var onPin: () -> Void = {}
    var onClose: () -> Void = {}
    /// Copies or saves the board, and returns what went wrong.
    var onExport: (BoardExport.Way) async -> String? = { _ in nil }
    /// Where the part is that Wisp says more about.
    var asked: CGRect?
    /// What a still picture shows of the last copy or save.
    var exported = ExportButtons.Outcome.none
    /// A fixed moment for a still picture. Nil plays every arrival live.
    var progress: Double?

    /// Room for the buttons above the paper, where they hide nothing of the board.
    nonisolated static let strip: CGFloat = 34
    /// Wisp's plane has its button up here. A stage has a line under its picture for that, and one button is enough.
    private var hasMotion: Bool { canPlay && laidOut.scene == nil && laidOut.motion?.isOffered == true }
    /// How wide the part of the strip is that takes clicks.
    var buttonsWidth: CGFloat {
        BoardButtons.width(hasLaTeX: hasLaTeX, hasMotion: hasMotion, hasFilm: film != nil) + (film?.hasSlip == true ? BoardFilm.slipRoom : 0)
    }

    /// The window for a sheet, with room for every button that a board can have. None has more than one of its own: math has LaTeX, a plane moves, and there
    /// can be a film of a stage.
    static func size(for paper: CGSize) -> CGSize {
        CGSize(width: max(paper.width, BoardButtons.width(hasLaTeX: false, hasFilm: true)), height: paper.height + strip)
    }

    /// The largest sheet that fits into a room.
    nonisolated static func paper(in room: CGSize) -> CGSize { CGSize(width: room.width, height: max(room.height - strip, 1)) }

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            BoardButtons(
                isPinned: isPinned, hasLaTeX: hasLaTeX, hasMotion: hasMotion, onReplay: onReplay, film: film, onPin: onPin, onClose: onClose,
                onExport: onExport, outcome: exported
            )
            .frame(height: Self.strip, alignment: .top)
            ZStack(alignment: .topLeading) {
                PaperSheet()
                BoardInkView(laidOut: laidOut, player: player, progress: progress)
                if let asked { PartOutline(place: asked).id("\(asked)").transition(PartOutline.change) }
            }
            .frame(width: paper.width, height: paper.height, alignment: .topLeading)
            .animation(.default, value: asked)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
    }
}

extension BoardCard {
    /// The card of an open board, with all that its buttons do.
    @MainActor
    init(_ board: OpenBoard, in drawings: Drawings) {
        self.init(
            laidOut: board.shown, paper: board.paper, isPinned: board.isPinned, hasLaTeX: board.board.latexKind != nil,
            player: drawings.motion.player(for: board.id), canPlay: drawings.motion.setting() != .never, film: Self.film(of: board, in: drawings),
            onReplay: { drawings.playAgain(board.id) }, onPin: { drawings.togglePin(board.id) }, onClose: { drawings.close(board.id) },
            onExport: { await drawings.export(board.id, $0) }, asked: board.askedPlace, progress: board.isAtRest ? 1 : nil
        )
    }

    @MainActor
    private static func film(of board: OpenBoard, in drawings: Drawings) -> BoardFilm? {
        guard board.laidOut.motion?.hasSteps == true else { return nil }
        return BoardFilm(films: drawings.films, board: board.id) { isSilent in
            // Its words may have come since.
            if let board = drawings.boards.first(where: { $0.id == board.id }) { drawings.onFilm?(board, isSilent) }
        }
    }
}

/// Whatever is on the paper of a board, which lies under it already.
struct BoardInkView: View {
    let laidOut: LaidOutVisual
    var player: StagePlayer?
    var progress: Double?

    var body: some View {
        switch laidOut {
        case let .sheet(sheet): SheetView(laidOut: sheet, progress: progress, showsPaper: false)
        case let .stage(scene):
            if let player, progress == nil { StageView(player, showsPaper: false) } else { StillStage(scene, showsPaper: false, progress: progress) }
        }
    }
}

/// The marks on one screen. Its size is that of the display, so a pixel of the picture lands where it was.
struct MarksLayer: View {
    let screen: DrawnScreen
    var progress: Double?

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Under the marks, because a spotlight dims what is around it.
            ForEach(screen.seenNotes, id: \.index) { ScreenNotesView($0.sheet, isStill: progress != nil, from: $0.start).transition(.asymmetric(insertion: .identity, removal: .opacity)) }
            marks
        }
        .animation(progress == nil ? .easeOut(duration: Self.leaving).delay(screen.lingering(at: .now)) : nil, value: screen.seenNotes.map(\.index))
        .ignoresSafeArea()
    }

    /// In seconds.
    private static let leaving = 0.18

    var marks: MarksView {
        MarksView(
            marks: screen.marks, size: screen.displayFrame.size,
            screenshot: CGSize(width: screen.picture.width, height: screen.picture.height), screen: screen.id,
            texture: screen.texture, taken: screen.taken, erased: screen.erased.union(screen.notes.keys), cues: screen.cues, controls: screen.controls,
            progress: progress
        )
    }
}
