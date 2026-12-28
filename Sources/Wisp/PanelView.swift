import AppKit
import SwiftUI
import WispCanvas
import WispCore

/// The contents of the menu bar panel: what Wisp is doing, setup, a typed question and the last answer.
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
            VStack(alignment: .leading, spacing: Self.spacing) {
                PanelHeader(onClose: onClose)
                StatusSection(state: state, permissions: permissions)
                PanelDivider(seed: "status")
            }
            .padding(.horizontal, Self.margin)
            ScrollView { sections.padding(.horizontal, Self.margin).padding(.vertical, Self.bleed) }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicatorsFlash(onAppear: true)
            VStack(alignment: .leading, spacing: Self.spacing) {
                PanelDivider(seed: "ask")
                PanelFooter(state: state)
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
    }

    /// Everything between the status and the footer. A switch goes into `Switch`, and what is rarely changed into `MoreSection`, so that
    /// all of it stays in sight.
    private var sections: some View {
        VStack(alignment: .leading, spacing: Self.spacing) {
            PermissionsSection(permissions: permissions, isShortcutBroken: isShortcutBroken, next: next)
            PanelDivider(seed: "permissions")
            ConnectionSection(state: state, isNext: next == .connect)
            PanelDivider(seed: "connection")
            AskSection(state: state, typed: state.typed, isEnabled: state.canAsk)
            HintButtons(state: state, tutor: state.tutor)
            SwitchesSection(defaults: state.defaults)
            BoardsSection(shelf: state.shelf, diary: state.diary)
            MoreSection(state: state)
            if let voice = state.speaker.natural { VoiceNotice(voice: voice) }
            if state.hasMemory { ConversationSection(state: state) }
        }
    }

    private var isShortcutBroken: Bool { state.shortcut == .notAllowed }

    private var next: SetupStep? {
        SetupStep.next(permissions: permissions, isShortcutBroken: isShortcutBroken, connection: state.connection)
    }
}

// MARK: - Header and status

private struct PanelHeader: View {
    let onClose: () -> Void

    private static let ember = EmberDrawing(size: CGSize(width: 21, height: 28), weight: 1.8)
    private static let crossRoom: CGFloat = 24
    /// Between the ink of the cross and the edge of its button, so that the ink ends where everything else does.
    private static let crossInset: CGFloat = 7.4

    var body: some View {
        HStack(alignment: .top, spacing: MarkColumn.gap) {
            EmberArt(drawing: Self.ember, ink: Theme.ink.ink.color).markColumn().accessibilityHidden(true)
            Text("Wisp")
                .font(Theme.titleFont)
                .overlay(alignment: .bottomLeading) {
                    InkSwash().fill(Theme.ink.accent.color).frame(width: 34, height: 5).offset(y: 4).accessibilityHidden(true)
                }
            Spacer()
            Button(action: onClose) {
                InkGlyphView(glyph: .cross, side: 17).frame(width: Self.crossRoom, height: Self.crossRoom).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.trailing, -Self.crossInset)
            .accessibilityLabel("Close")
        }
    }
}

private struct StatusSection: View {
    @ObservedObject var state: AppState
    @ObservedObject var permissions: Permissions

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: MarkColumn.gap) {
            // Its middle goes where the middle of a lowercase letter is.
            mark.markColumn().accessibilityHidden(true).alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            Text(message)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let action {
                Button(action, action: isAway ? { state.showCompanion() } : state.cancel).buttonStyle(PillStyle(seed: action)).frame(height: SteadyStatus.line)
            }
        }
        .modifier(SteadyStatus(isTalking: state.isTalking))
    }

    /// Hidden, and nothing is going on.
    private var isAway: Bool { state.isHidden && state.phase == .idle }

    private var message: String {
        switch state.phase {
        case .idle:
            return state.notice ?? (state.isHidden && state.canAsk ? "Wisp is hidden." : nil) ?? IdleMessage.text(
                permissions: permissions, shortcut: state.shortcut, connection: state.connection, shortcutName: state.shortcutName
            )
        case .listening: return state.isTalking ? "Listening. Click the microphone again to ask." : "Listening"
        case .thinking where state.isActing, .speaking where state.isActing:
            return "Working. Press Esc twice or click to stop."
        case .thinking: return "Looking at your screen"
        case .speaking: return state.notice ?? "Answering"
        case .failed(let reason): return reason
        }
    }

    private var action: String? {
        switch state.phase {
        case .idle: return isAway ? "Come back" : nil
        case .listening where state.isTalking: return "Cancel"
        case .listening, .thinking, .speaking: return "Stop"
        case .failed: return "Dismiss"
        }
    }

    @ViewBuilder private var mark: some View {
        switch StatusMark(state) {
        case .ready: InkDot(color: Theme.sage)
        case .active: InkDot(color: Theme.coral)
        case .needsYou: InkDot(color: Theme.apricot)
        case .failed: FailedMark()
        }
    }
}

// MARK: - Asking

private struct AskSection: View {
    @ObservedObject var state: AppState
    @ObservedObject var typed: TypedQuestion
    let isEnabled: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                InkTextField(hint: "Type a question instead", text: $typed.text, seed: "question", calls: typed.calls, onSubmit: ask)
                TalkButton(isOn: state.isTalking, onPress: state.clickMicrophone)
                Button("Ask", action: ask)
                    .buttonStyle(PillStyle(isProminent: !state.isTalking, seed: "Ask"))  // the microphone is coral then
                    .disabled(typed.isBlank && !state.isTalking)
            }
            .disabled(!isEnabled)
            PutAsideRow(typed: typed)
            ModelMenu(model: $state.model)
            ProofTip(proofs: state.proofs, model: state.model)
        }
    }

    private func ask() {
        if state.endTalk() { return }
        if let question = typed.take() { state.ask(question) }
    }
}

private struct PanelFooter: View {
    @ObservedObject var state: AppState

    var body: some View {
        HStack {
            Text("It looks when you hold the keys or ask.").panelCaption()
            Spacer()
            Button("Quit") { NSApp.terminate(nil) }.buttonStyle(PillStyle(seed: "Quit"))
        }
    }
}
