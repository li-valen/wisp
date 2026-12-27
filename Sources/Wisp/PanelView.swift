import AppKit
import SwiftUI
import WispCanvas
import WispCore

/// The contents of the menu bar panel: what Wisp is doing, setup, a typed question and the last answer.
///
/// It is a sheet of the paper that the boards are drawn on, cream or plum, whichever the system appearance asks for.
struct PanelView: View {
    static let width: CGFloat = 320
    private static let margin: CGFloat = 18

    @ObservedObject private var state: AppState
    @ObservedObject private var permissions: Permissions
    private let onClose: () -> Void
    private let onSizeChange: (CGSize) -> Void
    @Environment(\.ink) private var ink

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
            PermissionsSection(permissions: permissions, isShortcutBroken: state.shortcut == .notAllowed)
            PanelDivider(seed: "permissions")
            ConnectionSection(state: state)
            PanelDivider(seed: "connection")
            AskSection(state: state, isEnabled: state.canAsk)
            if !state.lastReply.isEmpty { ReplySection(state: state) }
            PanelDivider(seed: "ask")
            PanelFooter(state: state)
        }
        .padding(Self.margin)
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .font(Theme.bodyFont)
        .foregroundStyle(ink.ink.color)
        .tint(Theme.coral)
        .background { PaperSheet() }
        .onGeometryChange(for: CGSize.self, of: \.size, action: onSizeChange)
        // Holds the top edge still while the window catches up with a new height.
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

// MARK: - Header and status

private struct PanelHeader: View {
    let onClose: () -> Void
    @Environment(\.ink) private var ink

    private static let ember = EmberDrawing(size: CGSize(width: 21, height: 28), weight: 1.8)

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            EmberArt(drawing: Self.ember, ink: ink.ink.color).accessibilityHidden(true)
            Text("Wisp")
                .font(Theme.titleFont)
                .overlay(alignment: .bottomLeading) {
                    InkSwash().fill(ink.accent.color).frame(width: 34, height: 5).offset(y: 4).accessibilityHidden(true)
                }
            Spacer()
            Button(action: onClose) {
                InkGlyphView(glyph: .cross, side: 17).frame(width: 24, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
    }
}

private struct StatusSection: View {
    @ObservedObject var state: AppState
    @ObservedObject var permissions: Permissions

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            // Its middle goes where the middle of a lowercase letter is.
            InkDot(color: dotColor).alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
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
        guard state.canAsk else { return "Finish the setup below, and Wisp is ready." }
        if state.connection.kind == .apiKey, case .unreadable = state.connection.key {
            return "Wisp could not read your API key. It tries again when you ask something."
        }
        if state.shortcut == .voiceOver {
            return "The shortcut is off while VoiceOver is on, because both use Control and Option. Type your question."
        }
        guard permissions.allGranted else { return "You can type a question. Turn on the rest to ask out loud." }
        guard state.shortcut == .ready else {
            return "The shortcut is not working. Turn Wisp off and on again under Accessibility, or type your question."
        }
        return "Hold Control and Option, ask about your screen, then let go."
    }

    private var action: String? {
        switch state.phase {
        case .idle: return nil
        case .listening, .thinking, .speaking: return "Stop"
        case .failed: return "Dismiss"
        }
    }

    private var dotColor: Color {
        state.phase == .idle && state.isSetUp && state.shortcut == .ready ? Theme.sage : Theme.coral
    }
}

// MARK: - Asking

private struct AskSection: View {
    @ObservedObject var state: AppState
    let isEnabled: Bool
    @State private var question = ""
    @Environment(\.ink) private var ink

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TextField("Type a question instead", text: $question, prompt: ink.hint("Type a question instead"))
                    .inkField(seed: "question")
                    .onSubmit(ask)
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

private struct ReplySection: View {
    private static let maxHeight: CGFloat = 160

    @ObservedObject var state: AppState
    @State private var textHeight: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Last answer").panelCaption()
                Spacer()
                Button("Forget conversation", action: state.clearHistory)
                    .buttonStyle(.plain)
                    .font(Theme.captionFont)
                    .underline()
            }
            ScrollView {
                Text(state.lastReply)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self, of: \.size.height) { textHeight = $0 }
            }
            // A scroll view has no height of its own, so it follows the text up to a limit.
            .frame(height: min(textHeight, Self.maxHeight))
        }
    }
}

private struct PanelFooter: View {
    @ObservedObject var state: AppState

    var body: some View {
        HStack {
            Text("Wisp looks at your screen only when you ask.").panelCaption()
            Spacer()
            Button("Quit") { NSApp.terminate(nil) }.buttonStyle(PillStyle(seed: "Quit"))
        }
    }
}
