import SwiftUI
import WispCore

/// Beside the name of Wisp, where it never moves: a click puts the settings in the place of the last answer, and the next one takes them away.
///
/// They open by themselves when the shortcut needs the user, and are closed again the next time the panel opens.
struct MoreButton: View {
    @ObservedObject var state: AppState
    @ObservedObject private var shortcuts: ShortcutStore
    @ObservedObject private var memory: Memory
    @ObservedObject private var diary: Diary
    @ObservedObject private var door: Door

    init(state: AppState) {
        self.state = state
        (shortcuts, memory, diary, door) = (state.shortcuts, state.memory, state.diary, state.door)
    }

    var body: some View {
        Button { state.isShowingMore.toggle() } label: {
            HStack(spacing: 5) {
                // Something in there is worth knowing, but nothing is broken.
                if !state.isShowingMore, let hint { InkDot(color: Theme.apricot).help(hint) }
                Text("More")
                FoldArrow(isOpen: state.isShowingMore)
            }
            .frame(height: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("More settings")
        .accessibilityValue(state.isShowingMore ? "Open" : hint ?? "Closed")
        .onChange(of: shortcuts.needsUser, initial: true) { _, isNeeded in
            if isNeeded { state.isShowingMore = true }
        }
    }

    private var hint: String? { shortcuts.hint?.message ?? memory.problem ?? diary.problem ?? door.problem }
}

/// Between the lines under More, its groups, and its rows that unfold. All of it has to be in sight at once on a 14 inch display.
enum MoreSpace {
    static let line: CGFloat = 6, group: CGFloat = 10, fold: CGFloat = 8
}

/// What is rarely changed, by subject. A setting that takes more than a switch belongs in here.
struct MoreSection: View {
    @ObservedObject var state: AppState
    /// Whether the setup stands above all of this already.
    let isSettingUp: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: MoreSpace.group) {
            if state.rows.isMemoryFirst { memory }
            talking
            keeping
            SwitchLines(place: .tasks, defaults: state.defaults)
            PresenceSection(state: state)
            folded
            ReportRow(state: state)
        }
    }

    private var talking: some View {
        VStack(alignment: .leading, spacing: MoreSpace.line) {
            ShortcutSection(shortcuts: state.shortcuts, tip: Self.wayBack(isShortcutOn: state.shortcut == .ready, shortcut: state.shortcuts.shortcut))
            HearingSection(ears: state.ears)
            if let voice = state.speaker.natural {
                VoiceSection(voice: voice, onChoice: state.playSample)
                VoiceNotice(voice: voice)
            }
            SwitchPair(place: .hearing, defaults: state.defaults).padding(.top, 4)
            SwitchLines(place: .talking, defaults: state.defaults)
            MovementRow(drawings: state.drawings, defaults: state.defaults)
        }
    }

    private var keeping: some View {
        VStack(alignment: .leading, spacing: MoreSpace.line) {
            SwitchLines(place: .keeping, defaults: state.defaults)
            DiaryRow(diary: state.diary, isConfirming: asks(.deleteQuestions))
            PictureFolderRow(state: state)
        }
    }

    private var folded: some View {
        VStack(alignment: .leading, spacing: MoreSpace.fold) {
            if !isSettingUp { ConnectionRow(state: state, isOpen: isOpen(.connection)) }
            DoorSection(door: state.door, clipboard: state.clipboard, asksBeforeRisky: state.asksBeforeRisky, isOpen: isOpen(.door))
            SayingsSection(isOpen: isOpen(.sayings))
            SolversSection(solvers: state.solvers, isOpen: isOpen(.solvers))
            if !state.rows.isMemoryFirst { memory }
        }
    }

    private var memory: some View { MemorySection(state: state, isOpen: isOpen(.memory)) }

    private func isOpen(_ fold: PanelRows.Fold) -> Binding<Bool> {
        let others = state.rows.unfolded.subtracting([fold])
        return Binding { state.rows.unfolded.contains(fold) } set: { state.rows.unfolded = $0 ? others.union([fold]) : others }
    }

    private func asks(_ question: PanelRows.Question) -> Binding<Bool> {
        Binding { state.rows.question == question } set: { state.rows.question = $0 ? question : nil }
    }

    /// How to open the panel without its icon. The double tap only works while the shortcut does.
    static func wayBack(isShortcutOn: Bool, shortcut: TalkShortcut = .standard) -> String {
        guard isShortcutOn else { return "To open this panel without its icon, open Wisp again from Applications." }
        return "Tap \(shortcut.name)\(shortcut.caps.count > 1 ? " together" : "") twice to open this panel."
    }
}
