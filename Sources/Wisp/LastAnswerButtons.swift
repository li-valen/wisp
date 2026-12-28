import SwiftUI

/// Copies the last answer, or types it where the cursor is. The symbol becomes a check mark for a moment once it is copied.
struct LastAnswerButtons: View {
    private static let side: CGFloat = 24
    /// The buttons are higher than the caption beside them, and the row stays as high as that.
    private static let overlap: CGFloat = -4
    private static let checkTime: Duration = .milliseconds(1500)

    let state: AppState
    /// Counts the copies, so that a second one shows its check mark as long as the first.
    @State private var copies = 0
    @State var isCopied = false

    var body: some View {
        HStack(spacing: 2) {
            button(state.hasWrittenAnswer ? "Copy what is on the board" : "Copy the answer", action: copy) {
                if isCopied { InkDot(color: Theme.sage, side: 16, sign: .check) } else { InkGlyphView(glyph: .copy, side: 17) }
            }
            .accessibilityValue(isCopied ? "Copied" : "")
            button("Type it where the cursor is", action: state.insertLastAnswer) { InkGlyphView(glyph: .insert, side: 17) }
        }
        .padding(.vertical, Self.overlap)
        .task(id: copies) {
            guard isCopied else { return }
            // Waiting only fails when there is a newer copy, which then has its own time.
            do { try await Task.sleep(for: Self.checkTime) } catch { return }
            isCopied = false
        }
    }

    private func button(_ name: String, action: @escaping () -> Void, @ViewBuilder face: () -> some View) -> some View {
        let face = face()
        return Button(action: action) { face.frame(width: Self.side, height: Self.side).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .help(name)
            .accessibilityLabel(name)
    }

    private func copy() {
        let problem = state.copyLastAnswer()
        if let problem { state.notice = problem }
        (isCopied, copies) = (problem == nil, copies + 1)
        Announcer.announce(problem ?? "Copied")
    }
}
