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

    @ObservedObject private var state: AppState
    @ObservedObject private var permissions: Permissions
    private let onClose: () -> Void
    private let onSizeChange: (CGSize) -> Void

    init(state: AppState, onClose: @escaping () -> Void, onSizeChange: @escaping (CGSize) -> Void) {
        self.state = state
        self.permissions = state.permissions
        self.onClose = onClose
        self.onSizeChange = onSizeChange
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PanelHeader(onClose: onClose)
            StatusSection(state: state, permissions: permissions)
            PanelDivider(seed: "status")
            PermissionsSection(permissions: permissions, isShortcutBroken: isShortcutBroken, next: next)
            PanelDivider(seed: "permissions")
            ConnectionSection(state: state, isNext: next == .connect)
            PanelDivider(seed: "connection")
            AskSection(state: state, isEnabled: state.canAsk)
            ShortcutSection(shortcuts: state.shortcuts)
            SwitchesSection(defaults: state.defaults)
            if state.hasMemory { ConversationSection(state: state) }
            PanelDivider(seed: "ask")
            PanelFooter(state: state)
        }
        .padding(Self.margin)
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
            if let action { Button(action, action: state.cancel).buttonStyle(PillStyle(seed: action)) }
        }
    }

    private var message: String {
        switch state.phase {
        case .idle: return idleMessage
        case .listening: return "Listening"
        case .thinking: return "Looking at your screen"
        case .speaking: return "Answering"
        case .failed(let reason): return reason
        }
    }

    private var idleMessage: String {
        guard state.canAsk else { return "Finish the setup below to start." }
        if state.connection.kind == .apiKey, case .unreadable = state.connection.key {
            return "Wisp could not read your API key. It tries again when you ask something."
        }
        if state.shortcut == .voiceOver {
            return "The shortcut is off while VoiceOver is on, because both use Control and Option. "
                + "Type your question, or change the shortcut."
        }
        if state.shortcut == .refused {
            return "macOS did not hand \(state.shortcutName) to Wisp. Change the shortcut, or type your question."
        }
        guard permissions.allGranted else { return "You can type a question. Turn on the rest to ask out loud." }
        guard state.shortcut == .ready else {
            return "The shortcut is not working. Turn Wisp off and on again under Accessibility, or type your question."
        }
        return "Hold \(state.shortcutName), ask about your screen, then let go."
    }

    private var action: String? {
        switch state.phase {
        case .idle: return nil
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
    let isEnabled: Bool
    @State private var question = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                InkTextField(hint: "Type a question instead", text: $question, seed: "question", onSubmit: ask)
                Button("Ask", action: ask)
                    .buttonStyle(PillStyle(isProminent: true, seed: "Ask"))
                    .disabled(isBlank)
            }
            .disabled(!isEnabled)
            ModelMenu(model: $state.model)
        }
    }

    private var isBlank: Bool { question.allSatisfy(\.isWhitespace) }

    private func ask() {
        guard !isBlank else { return }
        state.ask(question)
        question = ""
    }
}

private struct PanelFooter: View {
    @ObservedObject var state: AppState

    var body: some View {
        HStack {
            Text("Wisp looks only when you ask.").panelCaption()
            Spacer()
            Button("Quit") { NSApp.terminate(nil) }.buttonStyle(PillStyle(seed: "Quit"))
        }
    }
}
