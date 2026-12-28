import SwiftUI
import WispCore

/// What is rarely changed, behind one row that keeps the panel short: the shortcut, where pictures go, and the voice. A setting that
/// takes more than a switch belongs in here.
///
/// The row opens by itself when the shortcut needs the user, and it is closed again the next time the panel opens.
struct MoreSection: View {
    @ObservedObject var state: AppState
    @ObservedObject private var shortcuts: ShortcutStore

    init(state: AppState) {
        self.state = state
        shortcuts = state.shortcuts
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button { state.isShowingMore.toggle() } label: { row }
                .buttonStyle(.plain)
                .accessibilityLabel("More settings")
                .accessibilityValue(state.isShowingMore ? "Open" : hint ?? "Closed")
            if state.isShowingMore { settings }
        }
        .onChange(of: shortcuts.needsUser, initial: true) { _, isNeeded in
            if isNeeded { state.isShowingMore = true }
        }
    }

    private var hint: String? { shortcuts.hint?.message ?? state.memory.problem }

    private var row: some View {
        HStack(spacing: 8) {
            Text("More").frame(maxWidth: .infinity, alignment: .leading)
            // Something in there is worth knowing, but nothing is broken.
            if !state.isShowingMore, let hint { InkDot(color: Theme.apricot).help(hint) }
            InkGlyphView(glyph: .down, side: 17).rotationEffect(.degrees(state.isShowingMore ? 180 : 0))
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder private var settings: some View {
        VStack(alignment: .leading, spacing: 8) {
            ShortcutSection(shortcuts: shortcuts)
            Text(Self.wayBack(isShortcutOn: state.shortcut == .ready, shortcut: shortcuts.shortcut)).panelCaption()
        }
        HearingSection(ears: state.ears)
        MemorySection(state: state)
        Text(Self.sentences).panelCaption()
        Text(Self.commands).panelCaption()
        PresenceSection(state: state)
        PictureFolderRow(state: state)
        DiaryRow(diary: state.diary)
        if let voice = state.speaker.natural { VoiceSection(voice: voice, onChoice: state.playSample) }
        ReportRow(state: state)
    }

    /// What Wisp understands by itself, which nobody would guess.
    static let sentences = """
    You can say “summarize this page”, “check my proof”, “copy that as LaTeX”, “play it again”, “bring back the kernel board” or “hide yourself”. \
    Circle something while you talk, and “this” means that.
    """

    /// How to open the panel without its icon. The double tap only works while the shortcut does.
    static func wayBack(isShortcutOn: Bool, shortcut: TalkShortcut = .standard) -> String {
        guard isShortcutOn else { return "To open this panel without its icon, open Wisp again from Applications." }
        return "Tap \(shortcut.name)\(shortcut.caps.count > 1 ? " together" : "") twice to open this panel."
    }
}
