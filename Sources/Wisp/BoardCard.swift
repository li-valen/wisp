import SwiftUI
import WispCanvas

/// A board as it is on the screen: the sheet of paper, with four small buttons above its corner.
struct BoardCard: View {
    let laidOut: LaidOutSheet
    /// The sheet, which can be larger than what is on it so far. It does not change while the board fills.
    let paper: CGSize
    let isPinned: Bool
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
    static let buttons = CGSize(width: 120, height: 28)

    /// The window for a sheet.
    static func size(for paper: CGSize) -> CGSize {
        CGSize(width: max(paper.width, buttons.width), height: paper.height + strip)
    }

    /// The largest sheet that fits into a room.
    nonisolated static func paper(in room: CGSize) -> CGSize { CGSize(width: room.width, height: max(room.height - strip, 1)) }

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            BoardButtons(isPinned: isPinned, onPin: onPin, onClose: onClose, onExport: onExport, outcome: exported)
                .frame(height: Self.strip, alignment: .top)
            ZStack(alignment: .topLeading) {
                BoardPaper()
                SheetView(laidOut: laidOut, progress: progress, showsPaper: false)
            }
            .frame(width: paper.width, height: paper.height, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
    }
}

private struct BoardPaper: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let theme = CanvasTheme.resolved(for: colorScheme)
        let sheet = RoundedRectangle(cornerRadius: CanvasTheme.cornerRadius, style: .continuous)
        sheet
            .fill(LinearGradient(colors: [theme.paper.color, theme.paperShade.color], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(sheet.strokeBorder(theme.paperEdge.color, lineWidth: 1))
    }
}

private struct BoardButtons: View {
    let isPinned: Bool
    let onPin: () -> Void
    let onClose: () -> Void
    let onExport: (BoardExport.Way) async -> String?
    @State var outcome: ExportButtons.Outcome
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 8) {
            if case let .failed(reason) = outcome { ExportProblem(reason: reason) }
            capsule.frame(width: BoardCard.buttons.width, height: BoardCard.buttons.height)
        }
    }

    private var capsule: some View {
        let theme = CanvasTheme.resolved(for: colorScheme)
        return HStack(spacing: 2) {
            ExportButtons(outcome: $outcome, onExport: onExport).foregroundStyle(theme.ink.color)
            button(isPinned ? "pin.fill" : "pin", isPinned ? "Unpin this board" : "Keep this board open", action: onPin)
                .foregroundStyle(isPinned ? theme.coral.ink.color : theme.ink.color)
            button("xmark", "Close this board", action: onClose).foregroundStyle(theme.ink.color)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.paper.color, in: Capsule())
        .overlay(Capsule().strokeBorder(theme.paperEdge.color, lineWidth: 1))
    }

    private func button(_ symbol: String, _ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).boardButton()
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
    }
}

/// The marks on one screen. Its size is that of the display, so a pixel of the picture lands where it was.
struct MarksLayer: View {
    let screen: DrawnScreen
    var progress: Double?

    var body: some View {
        MarksView(
            marks: screen.marks, size: screen.displayFrame.size,
            screenshot: CGSize(width: screen.picture.width, height: screen.picture.height), screen: screen.id,
            texture: screen.texture, progress: progress
        )
        .ignoresSafeArea()
    }
}
