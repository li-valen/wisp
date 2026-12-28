import AppKit
import SwiftUI
import WispCanvas
import WispCore

/// The contents of the menu bar panel: a typed question, what Wisp is doing and the last answer, and behind More the settings.
///
/// It is a sheet of the paper that the boards are drawn on, cream on every Mac.
struct PanelView: View {
    static let width: CGFloat = 320
    private static let margin: CGFloat = 18
    private static let spacing: CGFloat = 14
    /// The ink of a box reaches a little past it, and the part that scrolls must not cut that off.
    private static let bleed: CGFloat = 6

    @ObservedObject private var state: AppState
    @ObservedObject private var permissions: Permissions
    /// What the screen has room for.
    private let mostHeight: CGFloat
    private let onClose: () -> Void
    private let onSizeChange: (CGSize) -> Void

    init(
        state: AppState, mostHeight: CGFloat = .infinity, onClose: @escaping () -> Void, onSizeChange: @escaping (CGSize) -> Void
    ) {
        self.state = state
        self.permissions = state.permissions
        self.mostHeight = mostHeight
        self.onClose = onClose
        self.onSizeChange = onSizeChange
    }

    var body: some View {
        PanelStack(mostHeight: mostHeight - Self.margin * 2, spacing: Self.spacing - Self.bleed) {
            PanelTop(state: state, permissions: permissions, onClose: onClose).padding(.horizontal, Self.margin)
            scrolling
            VStack(alignment: .leading, spacing: Self.spacing) {
                PanelDivider(seed: "ask")
                PanelFooter()
            }
            .padding(.horizontal, Self.margin)
        }
        .padding(.vertical, Self.margin)
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .font(Theme.bodyFont)
        .foregroundStyle(Theme.ink.ink.color)
        .tint(Theme.coral)
        .environment(\.shortcutName, state.shortcutName)
        .background { PaperSheet() }
        .onGeometryChange(for: CGSize.self, of: \.size, action: onSizeChange)
        // Holds the top edge still while the window catches up with a new height.
        .frame(maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .light)
        .onChange(of: isSetupWanted, initial: true) { if $1 { state.rows.isSettingUp = true } }
    }

    // MARK: - What scrolls

    private enum Scroll {
        static let step: CGFloat = 24
        /// So much of what was in sight before the arrow is still there afterwards.
        static let overlap: CGFloat = 60

        static func next(after offset: CGFloat, inSight height: CGFloat) -> Int { Int((max(offset, 0) + max(height - overlap, step)) / step) }
    }

    /// The arrow sits on the line below, in the middle, where it hides nothing.
    private var scrolling: some View {
        InkScroll(name: "panel", step: Scroll.step, arrowPlace: .bottom, arrowDrop: Self.spacing - Self.bleed + MoreMark.side / 2 + 1, next: Scroll.next) {
            sections.padding(.horizontal, Self.margin).padding(.vertical, Self.bleed)
        }
        // Another page begins at its top.
        .id([state.isShowingMore, state.rows.isMemoryFirst])
        .zIndex(1)
    }

    @ViewBuilder private var sections: some View {
        VStack(alignment: .leading, spacing: Self.spacing) {
            if !state.isShowingMore {
                ConversationSection(state: state)
                HintButtons(state: state, tutor: state.tutor)
            }
            if isSettingUp {
                PanelDivider(seed: "status")
                SetupSections(state: state, permissions: permissions)
            }
            PanelDivider(seed: "connection")
            if state.isShowingMore { MoreSection(state: state, isSettingUp: isSettingUp) } else { EverydaySection(state: state) }
        }
    }

    // MARK: - The setup

    private var isSettingUp: Bool { state.rows.isSettingUp || isSetupWanted }

    /// Whoever has the same rows open under More, for example to take the key away, finishes there.
    private var isSetupWanted: Bool {
        state.needsSetup && !(state.isShowingMore && state.rows.unfolded.contains(.connection))
    }
}

private struct PanelFooter: View {
    private static let looks = """
    It takes pictures of your screens while you hold the keys or talk here, with a typed question, and while it does something for you.
    """

    var body: some View {
        HStack {
            Text("Wisp looks only when you ask.").panelCaption().help(Self.looks)
            Spacer()
            Button("Quit") { NSApp.terminate(nil) }.buttonStyle(PillStyle(seed: "Quit"))
        }
    }
}
