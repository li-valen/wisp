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
            StatusSection(state: state, isSetUp: state.isSetUp)
            PanelDivider()
            PermissionsSection(permissions: permissions)
            KeySection(state: state)
            PanelDivider()
            AskSection(state: state, isEnabled: state.hasKey && permissions.screen)
            if !state.lastReply.isEmpty { ReplySection(state: state) }
            PanelDivider()
            PanelFooter(state: state)
        }
        .padding(16)
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .font(Theme.bodyFont)
        .foregroundStyle(Theme.plum)
        .tint(Theme.coral)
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
    let isSetUp: Bool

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
        case .idle where !isSetUp: return "Finish the setup below, and Wisp is ready."
        case .idle where !state.isHotkeyReady: return "The shortcut is not working. Reopen Wisp, or type your question."
        case .idle: return "Hold Control and Option, ask about your screen, then let go."
        case .listening: return "Listening"
        case .thinking: return "Looking at your screen"
        case .speaking: return "Answering"
        case .failed(let reason): return reason
        }
    }

    private var action: String? {
        switch state.phase {
        case .idle: return nil
        case .listening, .thinking, .speaking: return "Stop"
        case .failed: return "Dismiss"
        }
    }

    private var dotColor: Color {
        state.phase == .idle && isSetUp && state.isHotkeyReady ? Theme.sage : Theme.coral
    }
}

// MARK: - Setup

private struct PermissionsSection: View {
    @ObservedObject var permissions: Permissions

    var body: some View {
        if permissions.allGranted {
            DoneRow(text: "Permissions are on")
        } else {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Permissions.Kind.allCases, id: \.self) { kind in
                    PermissionRow(kind: kind, isGranted: permissions.isGranted(kind)) { permissions.request(kind) }
                }
                if !permissions.screen {
                    Text("macOS may ask you to reopen Wisp after you turn on Screen Recording.")
                        .panelCaption()
                }
            }
        }
    }
}

private struct PermissionRow: View {
    let kind: Permissions.Kind
    let isGranted: Bool
    let onRequest: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: kind.symbol).frame(width: 20).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(kind.title)
                Text(kind.reason).panelCaption()
            }
            Spacer(minLength: 0)
            if isGranted {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Theme.plum, Theme.sage)
                    .accessibilityLabel("On")
            } else {
                Button("Allow", action: onRequest)
                    .buttonStyle(PillStyle(isProminent: true))
                    .accessibilityLabel("Allow \(kind.title)")
            }
        }
    }
}

private extension Permissions.Kind {
    var title: String {
        switch self {
        case .screen: return "Screen Recording"
        case .microphone: return "Microphone"
        case .speech: return "Speech Recognition"
        case .accessibility: return "Accessibility"
        }
    }

    var reason: String {
        switch self {
        case .screen: return "To see what you ask about"
        case .microphone: return "To hear you while the keys are down"
        case .speech: return "To turn your question into text"
        case .accessibility: return "To notice Control and Option"
        }
    }

    var symbol: String {
        switch self {
        case .screen: return "display"
        case .microphone: return "mic"
        case .speech: return "waveform"
        case .accessibility: return "keyboard"
        }
    }
}

private struct KeySection: View {
    @ObservedObject var state: AppState
    @State private var draft = ""
    @State private var isConfirmingRemoval = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if state.hasKey { savedRow } else { entryRow }
            Text(note).panelCaption()
        }
    }

    private var note: String {
        let storage = "It is kept in this Mac's Keychain and sent only to Anthropic."
        return state.hasKey ? storage : "You can make a key in the Claude Console. " + storage
    }

    private var entryRow: some View {
        HStack(spacing: 8) {
            SecureField("Anthropic API key", text: $draft)
                .textFieldStyle(.roundedBorder)
                .onSubmit(save)
            Button("Save", action: save)
                .buttonStyle(PillStyle(isProminent: true))
                .disabled(draft.isEmpty)
        }
    }

    @ViewBuilder private var savedRow: some View {
        if isConfirmingRemoval {
            HStack(spacing: 8) {
                Text("Remove the API key?").frame(maxWidth: .infinity, alignment: .leading)
                Button("Keep") { isConfirmingRemoval = false }.buttonStyle(PillStyle())
                Button("Remove", action: remove).buttonStyle(PillStyle(isProminent: true))
            }
        } else {
            HStack(spacing: 8) {
                DoneRow(text: "API key is saved")
                Button("Remove") { isConfirmingRemoval = true }.buttonStyle(PillStyle())
            }
        }
    }

    private func save() {
        guard !draft.isEmpty else { return }
        state.saveKey(draft)
        if state.hasKey { draft = "" }
    }

    private func remove() {
        isConfirmingRemoval = false
        state.removeKey()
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
            Button("Quit") { NSApp.terminate(nil) }.buttonStyle(PillStyle())
        }
    }
}

// MARK: - Pieces

private struct DoneRow: View {
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Theme.plum, Theme.sage)
                .accessibilityHidden(true)
            Text(text)
            Spacer(minLength: 0)
        }
    }
}

private struct PanelDivider: View {
    var body: some View {
        Rectangle().fill(Theme.plum.opacity(0.12)).frame(height: 1)
    }
}

/// Plum on coral or on a light tint, because white on coral is too faint to read.
private struct PillStyle: ButtonStyle {
    var isProminent = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .padding(.horizontal, 11)
            .padding(.vertical, 4)
            .background(isProminent ? Theme.coral : Theme.plum.opacity(0.1), in: Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
            .contentShape(Capsule())
    }
}

private extension Text {
    func panelCaption() -> some View {
        font(Theme.captionFont)
            .foregroundStyle(Theme.plum.opacity(0.7))
            .fixedSize(horizontal: false, vertical: true)
    }
}
