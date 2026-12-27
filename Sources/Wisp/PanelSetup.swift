import SwiftUI
import WispCanvas

// MARK: - Permissions

struct PermissionsSection: View {
    @ObservedObject var permissions: Permissions
    /// macOS can list a permission as on and still not honor it, for example after the app was rebuilt.
    let isShortcutBroken: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if permissions.allGranted, !isShortcutBroken {
                DoneRow(text: "Permissions are on")
            } else {
                ForEach(Permissions.Kind.allCases, id: \.self, content: row)
            }
            if !permissions.screen {
                Text("macOS may ask you to reopen Wisp after you turn on Screen Recording.").panelCaption()
            }
            if permissions.needsFirstPicture { firstPicture }
            if let problem = permissions.problem { Text(problem).panelCaption() }
        }
    }

    private func row(for kind: Permissions.Kind) -> some View {
        let needsRepair = kind == .accessibility && permissions.accessibility && isShortcutBroken
        return PermissionRow(kind: kind, isGranted: permissions.isGranted(kind) && !needsRepair) {
            if needsRepair { permissions.openSettings(for: kind) } else { permissions.request(kind) }
        }
    }

    private var firstPicture: some View {
        HStack(spacing: 10) {
            Text("macOS asks once more before the first picture. Answer it now, so it does not interrupt a question.")
                .panelCaption()
            Spacer(minLength: 0)
            Button("Continue", action: permissions.takeFirstPicture)
                .buttonStyle(PillStyle(isProminent: true, seed: "Continue"))
        }
    }
}

private struct PermissionRow: View {
    let kind: Permissions.Kind
    let isGranted: Bool
    let onRequest: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            KindMark(kind: kind).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(kind.title)
                Text(kind.reason).panelCaption()
            }
            Spacer(minLength: 0)
            if isGranted {
                DoneMark()
                    .accessibilityElement()
                    .accessibilityLabel("On")
            } else {
                Button("Allow", action: onRequest)
                    .buttonStyle(PillStyle(isProminent: true, seed: kind.title))
                    .accessibilityLabel("Allow \(kind.title)")
            }
        }
    }
}

/// What the permission is about, in ink over a dab of marker.
private struct KindMark: View {
    let kind: Permissions.Kind
    @Environment(\.ink) private var ink

    var body: some View {
        ZStack {
            InkPatch(radius: 5).fill(marker.tint.opacity(ink.washStrength * 2).color).frame(width: 20, height: 15).offset(x: 1.6, y: 2.4)
            InkGlyphView(glyph: kind.glyph)
        }
        .frame(width: 24, height: 22)
    }

    private var marker: CanvasTheme.Marker {
        switch kind {
        case .screen: return ink.lilac
        case .microphone: return ink.coral
        case .speech: return ink.apricot
        case .accessibility: return ink.sage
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

    var glyph: InkGlyph {
        switch self {
        case .screen: return .screen
        case .microphone: return .microphone
        case .speech: return .voice
        case .accessibility: return .keyboard
        }
    }
}

// MARK: - API key

struct KeySection: View {
    @ObservedObject var state: AppState
    @State private var draft = ""
    @State private var isConfirmingRemoval = false
    @Environment(\.ink) private var ink

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch state.connection.key {
            case .saved:
                savedRow("API key is saved")
                Text(Self.storage).panelCaption()
            case .unreadable(let reason):
                savedRow("API key cannot be read", isUsable: false)
                Text(reason).panelCaption()
                entryRow
            case .missing:
                entryRow
                Text("Use a key that belongs to one workspace. It is billed separately from any claude.ai plan. "
                    + Self.storage).panelCaption()
                LinkPill(
                    title: "Open the Claude Console", address: "https://platform.claude.com/keys/api-keys", onFailure: state.fail
                )
            }
        }
    }

    private static let storage = "The key is kept in this Mac's Keychain and sent only to Anthropic."

    private var entryRow: some View {
        HStack(spacing: 8) {
            SecureField("Anthropic API key", text: $draft, prompt: ink.hint("Anthropic API key"))
                .inkField(seed: "key")
                .onSubmit(save)
            Button("Save", action: save)
                .buttonStyle(PillStyle(isProminent: true, seed: "Save"))
                .disabled(draft.isEmpty)
        }
    }

    @ViewBuilder private func savedRow(_ text: String, isUsable: Bool = true) -> some View {
        if isConfirmingRemoval {
            HStack(spacing: 8) {
                Text("Remove the API key?").frame(maxWidth: .infinity, alignment: .leading)
                Button("Keep") { isConfirmingRemoval = false }.buttonStyle(PillStyle(seed: "Keep"))
                Button("Remove", action: remove).buttonStyle(PillStyle(isProminent: true, seed: "Remove"))
            }
        } else {
            HStack(spacing: 8) {
                if isUsable { DoneRow(text: text) } else { Text(text).frame(maxWidth: .infinity, alignment: .leading) }
                Button("Remove") { isConfirmingRemoval = true }.buttonStyle(PillStyle(seed: "Remove"))
            }
        }
    }

    private func save() {
        guard !draft.isEmpty else { return }
        state.saveKey(draft)
        if state.connection.key == .saved { draft = "" }
    }

    private func remove() {
        isConfirmingRemoval = false
        state.removeKey()
    }
}
