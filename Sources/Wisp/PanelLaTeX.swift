import SwiftUI

/// Copies the newest board with math while there is one.
struct LaTeXRow: View {
    private static let title = "Copy as LaTeX"
    private static let feedback: Duration = .seconds(2)

    @ObservedObject var state: AppState
    @ObservedObject var drawings: Drawings
    /// What came of the last click. A fixed one is for a still picture.
    @State var copy: LaTeXCopy?
    /// Right after a click that copied something.
    @State var isChecked = false
    @State private var clicks = 0

    var body: some View {
        if let newest = drawings.boards.withMath.last {
            VStack(alignment: .leading, spacing: 6) {
                Button { click(on: newest) } label: { face }
                    .buttonStyle(PillStyle(seed: Self.title))
                    .accessibilityLabel(isChecked ? "Copied" : Self.title)
                    .accessibilityHint("Copies the newest board with math")
                if let copy, copy.words != LaTeXCopy.copied { Text(copy.words).panelCaption() }
            }
            .task(id: clicks) { await forget() }
            .onChange(of: newest.board) { (copy, isChecked) = (nil, false) }
        }
    }

    /// As wide with one text as with the other, so that the button keeps its shape.
    private var face: some View {
        Text(Self.title).opacity(isChecked ? 0 : 1).overlay {
            if isChecked {
                HStack(spacing: 4) {
                    InkGlyphView(glyph: .check, side: 13)
                    Text("Copied")
                }
            }
        }
    }

    private func click(on board: OpenBoard) {
        let result = state.copyLaTeX(of: [board])
        (copy, isChecked) = (result, result.isDone)
        clicks += 1
        Announcer.announce(result.words)
    }

    /// The button offers to copy again after a moment, whatever came of the click: something else can be on the clipboard by then.
    /// Words about what is wrong stay until the board changes.
    private func forget() async {
        guard clicks > 0 else { return }
        do { try await Task.sleep(for: Self.feedback) } catch { return }  // clicked again, or the panel closed
        isChecked = false
        copy = copy?.afterAMoment
    }
}

extension LaTeXCopy {
    /// What the panel still says after the button has gone back to its offer.
    var afterAMoment: LaTeXCopy? { isWhole ? nil : self }
}
