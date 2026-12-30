import SwiftUI

/// What is unfolded in the panel, and which small question waits there. All of it is over when the panel closes.
struct PanelRows: Equatable {
    enum Fold: Hashable { case connection, door, sayings, memory, solvers }
    enum Question { case removeKey, removeOtherKey, deleteQuestions }

    var unfolded: Set<Fold> = []
    /// Only one at a time. Escape takes it back.
    var question: Question?
    /// The setup came to the top because something was missing. It stays there once it is done, so that nothing jumps away under the pointer.
    var isSettingUp = false
    /// Somebody asked what Wisp remembers, so the list stands above the settings.
    var isMemoryFirst = false

    /// With the list of what Wisp remembers in sight, and the rest as it is.
    var showingMemory: PanelRows {
        PanelRows(unfolded: unfolded.union([.memory]), question: question, isSettingUp: isSettingUp, isMemoryFirst: true)
    }
}

/// One row with an arrow, and what is behind it.
struct FoldRow<Content: View>: View {
    let title: String
    /// How it stands with what is behind it, in a word or two.
    var note = ""
    var tip = ""
    @Binding var isOpen: Bool
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { isOpen.toggle() } label: { row }
                .buttonStyle(.plain)
                .help(tip)
                .accessibilityLabel(title)
                .accessibilityValue([isOpen ? "Open" : "Closed", note].filter { !$0.isEmpty }.joined(separator: ", "))
            if isOpen { content.padding(.bottom, 6) }
        }
    }

    private var row: some View {
        HStack(spacing: 8) {
            Text(title)
            Spacer(minLength: 0)
            Text(note).panelCaption()
            FoldArrow(isOpen: isOpen)
        }
        .contentShape(Rectangle())
    }
}

/// Points down while something is folded, and up while it can be folded again.
struct FoldArrow: View {
    let isOpen: Bool

    var body: some View { InkGlyphView(glyph: .down, side: 17).rotationEffect(.degrees(isOpen ? 180 : 0)) }
}

/// A setting with its name in front. All of them begin at one line and end at the margin.
struct SettingRow<Content: View>: View {
    /// Room for "Microphone".
    private static var nameWidth: CGFloat { 74 }

    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 10) {
            Text(title).frame(width: Self.nameWidth, alignment: .leading).accessibilityHidden(true)
            content.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
