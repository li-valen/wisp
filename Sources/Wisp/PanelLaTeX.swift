import SwiftUI

/// Copies the newest board while that is one with math.
struct LaTeXRow: View {
    private static let feedback: Duration = .seconds(2)

    @ObservedObject var state: AppState
    @ObservedObject var drawings: Drawings
    /// What came of the last click. A fixed one is for a still picture.
    @State var copy: LaTeXCopy?
    @State private var clicks = 0

    var body: some View {
        if let newest = drawings.boards.last, newest.board.hasMath {
            VStack(alignment: .leading, spacing: 6) {
                Button { click(on: newest) } label: {
                    HStack(spacing: 5) {
                        if isDone { Image(systemName: "checkmark").accessibilityHidden(true) }
                        Text(isDone ? "Copied" : "Copy as LaTeX")
                    }
                }
                .buttonStyle(PillStyle())
                .accessibilityHint("Copies the newest board")
                if let copy, copy.words != LaTeXCopy.copied { Text(copy.words).panelCaption() }
            }
            .task(id: clicks) { await forget() }
            .onChange(of: newest.board) { copy = nil }
        }
    }

    private var isDone: Bool { copy?.isDone ?? false }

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
