import SwiftUI

/// Copies the newest board while that is one with math.
struct LaTeXRow: View {
    private static let title = "Copy as LaTeX"
    private static let feedback: Duration = .seconds(2)

    @ObservedObject var state: AppState
    @ObservedObject var drawings: Drawings
    /// What came of the last click. A fixed one is for a still picture.
    @State var copy: LaTeXCopy?
    @State private var clicks = 0

    var body: some View {
        if let newest = drawings.boards.last, newest.board.hasMath {
            VStack(alignment: .leading, spacing: 6) {
                Button { click(on: newest) } label: { face }
                    .buttonStyle(PillStyle(seed: Self.title))
                    .accessibilityLabel(isDone ? "Copied" : Self.title)
                    .accessibilityHint("Copies the newest board")
                if let copy, copy.words != LaTeXCopy.copied { Text(copy.words).panelCaption() }
            }
            .task(id: clicks) { await forget() }
            .onChange(of: newest.board) { copy = nil }
        }
    }

    private var isDone: Bool { copy?.isDone ?? false }

    /// As wide with one text as with the other, so that the button keeps its shape.
    private var face: some View {
        Text(Self.title).opacity(isDone ? 0 : 1).overlay {
            if isDone {
                HStack(spacing: 4) {
                    InkGlyphView(glyph: .check, side: 13)
                    Text("Copied")
                }
            }
        }
    }

    private func click(on board: OpenBoard) {
        let result = state.copyLaTeX(of: board.board)
        copy = result
        clicks += 1
        Announcer.announce(result.words)
    }

    /// The button offers to copy again after a moment. A line that was named as wrong stays until the board changes.
    private func forget() async {
        guard clicks > 0, copy?.words == LaTeXCopy.copied else { return }
        do { try await Task.sleep(for: Self.feedback) } catch { return }  // clicked again, or the panel closed
        copy = nil
    }
}
