import SwiftUI
import WispCanvas

/// A board as it is on the screen: the sheet of paper, with a row of small buttons above its corner.
struct BoardCard: View {
    let laidOut: LaidOutSheet
    /// The sheet, which can be larger than what is on it so far. It does not change while the board fills.
    let paper: CGSize
    let isPinned: Bool
    /// Whether there is math on it that can be copied as LaTeX.
    var hasLaTeX = false
    var onReplay: () -> Void = {}
    var onPin: () -> Void = {}
    var onClose: () -> Void = {}
    /// Copies or saves the board, and returns what went wrong.
    var onExport: (BoardExport.Way) async -> String? = { _ in nil }
    /// What a still picture shows of the last copy or save.
    var exported = ExportButtons.Outcome.none
    /// A fixed moment for a still picture. Nil plays every arrival live.
    var progress: Double?

    /// Room for the buttons above the paper, where they hide nothing of the board.
    nonisolated static let strip: CGFloat = 34
    /// The motion of a plane is over in a moment, often before anybody looks. So it is offered again.
    private var hasMotion: Bool { laidOut.replayed != nil }
    var buttonsWidth: CGFloat { BoardButtons.width(hasLaTeX: hasLaTeX, hasMotion: hasMotion) }

    /// The window for a sheet, with room for every button that a board can have. No board has both math for LaTeX and a motion.
    static func size(for paper: CGSize) -> CGSize {
        CGSize(width: max(paper.width, BoardButtons.width(hasLaTeX: true)), height: paper.height + strip)
    }

    /// The largest sheet that fits into a room.
    nonisolated static func paper(in room: CGSize) -> CGSize { CGSize(width: room.width, height: max(room.height - strip, 1)) }

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            BoardButtons(
                isPinned: isPinned, hasLaTeX: hasLaTeX, hasMotion: hasMotion, onReplay: onReplay, onPin: onPin, onClose: onClose,
                onExport: onExport, outcome: exported
            )
            .frame(height: Self.strip, alignment: .top)
            ZStack(alignment: .topLeading) {
                PaperSheet()
                SheetView(laidOut: laidOut, progress: progress, showsPaper: false)
            }
            .frame(width: paper.width, height: paper.height, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
    }
}

/// The marks on one screen. Its size is that of the display, so a pixel of the picture lands where it was.
struct MarksLayer: View {
    let screen: DrawnScreen
    var progress: Double?

    var body: some View { marks.ignoresSafeArea() }

    var marks: MarksView {
        MarksView(
            marks: screen.marks, size: screen.displayFrame.size,
            screenshot: CGSize(width: screen.picture.width, height: screen.picture.height), screen: screen.id,
            texture: screen.texture, taken: screen.taken, erased: screen.erased, cues: screen.cues, controls: screen.controls,
            progress: progress
        )
    }
}
