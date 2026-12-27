import AppKit
import SwiftUI
import WispCore

/// The contents of the menu bar panel: what Wisp is doing, setup, a typed question and the last answer.
struct PanelView: View {
    static let width: CGFloat = 320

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
            PanelDivider()
            PermissionsSection(permissions: permissions, isShortcutBroken: state.shortcut == .notAllowed)
            PanelDivider()
            ConnectionSection(state: state)
            PanelDivider()
            AskSection(state: state, isEnabled: state.canAsk)
            ShortcutSection(shortcuts: state.shortcuts)
            SwitchesSection(defaults: state.defaults)
            if state.hasMemory { ConversationSection(state: state) }
            PanelDivider()
            PanelFooter(state: state)
        }
        .padding(16)
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .font(Theme.bodyFont)
        .foregroundStyle(Theme.plum)
        .tint(Theme.coral)
        .environment(\.shortcutName, state.shortcutName)
        .background(Theme.cream, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onGeometryChange(for: CGSize.self, of: \.size, action: onSizeChange)
        // Holds the top edge still while the window catches up with a new height.
        .frame(maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .light)
    }
}

// MARK: - Header and status

private struct PanelHeader: View {
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                EmberShape().fill(Theme.coral)
                EmberShape().fill(Theme.cream).frame(width: 7, height: 9).offset(y: 3)
            }
            .frame(width: 17, height: 21)
            .accessibilityHidden(true)
            Text("Wisp").font(Theme.titleFont)
            Spacer()
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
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
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle()
                .fill(dotColor)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            Text(message)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let action { Button(action, action: state.cancel).buttonStyle(PillStyle()) }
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
            return "The shortcut is off while VoiceOver is on, because both use Control and Option. Type your question, or change the shortcut."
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

    private var dotColor: Color {
        state.phase == .idle && state.isSetUp && state.shortcut == .ready ? Theme.sage : Theme.coral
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
                TextField("Type a question instead", text: $question)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(ask)
                Button("Ask", action: ask)
                    .buttonStyle(PillStyle(isProminent: true))
                    .disabled(isBlank)
            }
            .disabled(!isEnabled)
            Picker("Model", selection: $state.model) {
                ForEach(ClaudeModel.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            .pickerStyle(.menu)
        }
    }

    private var isBlank: Bool { question.allSatisfy(\.isWhitespace) }

    private func ask() {
        guard !isBlank else { return }
        state.ask(question)
        question = ""
    }
}

/// The last answer, if there was one, and a way to forget everything that was asked.
private struct ConversationSection: View {
    private static let maxHeight: CGFloat = 160

    @ObservedObject var state: AppState
    @State private var textHeight: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(state.lastReply.isEmpty ? "No answer yet" : "Last answer").panelCaption()
                Spacer()
                Button("Forget conversation", action: state.clearHistory)
                    .buttonStyle(.plain)
                    .font(Theme.captionFont)
                    .underline()
            }
            if !state.lastReply.isEmpty { answer }
        }
    }

    private var answer: some View {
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

private struct PanelFooter: View {
    @ObservedObject var state: AppState

    var body: some View {
        HStack {
            Text("Wisp looks at your screen only when you ask.").panelCaption()
            Spacer()
            Button("Quit") { NSApp.terminate(nil) }.buttonStyle(PillStyle())
        }
    }
}
