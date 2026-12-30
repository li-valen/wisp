import SwiftUI
import WispCanvas

// MARK: - Permissions

struct PermissionsSection: View {
    @ObservedObject var permissions: Permissions
    /// macOS can list a permission as on and still not honor it, for example after the app was rebuilt.
    let isShortcutBroken: Bool
    /// What the user should do next, if anything is left.
    let next: SetupStep?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if permissions.allGranted, !isShortcutBroken {
                MarkRow(text: "Permissions are on")
                if permissions.isMissingForSteps { row(for: .accessibility) }
            } else {
                ForEach(permissions.needed, id: \.self, content: row)
            }
            if !permissions.screen {
                Text(permissions.screenHint).panelCaption()
            }
            if permissions.needsFirstPicture { firstPicture }
            if let problem = permissions.problem { Text(problem).panelCaption() }
        }
    }

    private func row(for kind: Permissions.Kind) -> some View {
        let needsRepair = kind == .accessibility && permissions.accessibility && isShortcutBroken
        return PermissionRow(
            kind: kind, isGranted: permissions.isGranted(kind) && !needsRepair, isNext: next == .allow(kind),
            isForShortcut: !permissions.isMissingForSteps
        ) {
            if needsRepair { permissions.openSettings(for: kind) } else { permissions.request(kind) }
        }
    }

    private var firstPicture: some View {
        HStack(spacing: MarkColumn.gap) {
            InkDot(color: Theme.apricot).markColumn().accessibilityHidden(true)
            Text("macOS asks once more before the first picture.").panelCaption()
            Spacer(minLength: 0)
            Button("Continue", action: permissions.takeFirstPicture)
                .buttonStyle(PillStyle(isProminent: next == .firstPicture, seed: "Continue"))
        }
    }
}

private struct PermissionRow: View {
    let kind: Permissions.Kind
    let isGranted: Bool
    let isNext: Bool
    /// Whether the shortcut needs it, too.
    let isForShortcut: Bool
    let onRequest: () -> Void
    @Environment(\.shortcutName) private var shortcutName

    var body: some View {
        HStack(spacing: MarkColumn.gap) {
            KindMark(kind: kind).markColumn().accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(kind.title)
                Text(kind.reason(for: isForShortcut ? shortcutName : nil)).panelCaption()
            }
            Spacer(minLength: 0)
            if isGranted {
                DoneMark()
                    .accessibilityElement()
                    .accessibilityLabel("On")
            } else {
                Button("Allow", action: onRequest)
                    .buttonStyle(PillStyle(isProminent: isNext, seed: kind.title))
                    .accessibilityLabel("Allow \(kind.title)")
            }
        }
    }
}

/// What the permission is about, in ink over a dab of marker.
private struct KindMark: View {
    let kind: Permissions.Kind

    var body: some View {
        ZStack {
            InkPatch(radius: 5).fill(marker.tint.opacity(0.52).color).frame(width: 20, height: 15).offset(x: 1.6, y: 2.4)
            InkGlyphView(glyph: kind.glyph)
        }
        .frame(height: 22)
    }

    private var marker: CanvasTheme.Marker {
        switch kind {
        case .screen: return Theme.ink.lilac
        case .microphone: return Theme.ink.coral
        case .speech: return Theme.ink.apricot
        case .accessibility: return Theme.ink.sage
        }
    }
}

extension Permissions.Kind {
    var title: String {
        switch self {
        case .screen: return "Screen Recording"
        case .microphone: return "Microphone"
        case .speech: return "Speech Recognition"
        case .accessibility: return "Accessibility"
        }
    }

    /// - Parameter shortcut: The keys that Wisp cannot notice without it, if there are any.
    func reason(for shortcut: String?) -> String {
        switch self {
        case .screen: return "To see what you ask about"
        case .microphone: return "To hear what you ask"
        case .speech: return "To turn your question into text"
        case .accessibility:
            return (shortcut.map { "To notice \($0), to click" } ?? "To click") + " and type for you, and to read a proof you select"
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
    /// Whether this is what the user should do next.
    let isNext: Bool
    @State var draft = ""
    @State var check = Check.none

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch state.connection.key {
            case .reading: Text("Asking the Keychain for your key\u{2026}")
            case .saved:
                savedRow("API key is saved")
                Text(Self.storage).panelCaption()
            case .unreadable(let reason):
                savedRow("API key cannot be read", isUsable: false)
                Text(reason).panelCaption()
                entryRow
            case .missing:
                Text("Use a key that belongs to one workspace. It is billed apart from any claude.ai plan.").panelCaption()
                entryRow
                Text(check.caption).panelCaption()
                LinkPill(
                    title: "Open the Claude Console", address: "https://platform.claude.com/keys/api-keys",
                    isProminent: isNext && draft.isEmpty, onFailure: state.fail
                )
            }
        }
    }

    private static let storage = "Kept in your Keychain and sent only to Anthropic."

    /// How it stands with the key in the field.
    enum Check {
        case none, running, refused

        /// One line each, so that nothing moves.
        var caption: String {
            switch self {
            case .none: KeySection.storage
            case .running: "Asking Anthropic whether it knows the key\u{2026}"
            case .refused: "This key is not saved."
            }
        }
    }

    private var entryRow: some View {
        HStack(spacing: 8) {
            InkTextField(hint: "Anthropic API key", text: $draft, isSecret: true, seed: "key", onSubmit: save)
            Button("Save", action: save)
                .buttonStyle(PillStyle(isProminent: true, seed: "Save"))
                .disabled(draft.isEmpty || check == .running)
        }
        .onChange(of: draft) { if check == .refused { check = .none } }
    }

    @ViewBuilder private func savedRow(_ text: String, isUsable: Bool = true) -> some View {
        if state.rows.question == .removeKey {
            HStack(spacing: 8) {
                Text("Remove the API key?").frame(maxWidth: .infinity, alignment: .leading)
                Button("Keep") { state.rows.question = nil }.buttonStyle(PillStyle(seed: "Keep"))
                Button("Remove", action: remove).buttonStyle(PillStyle(isProminent: true, seed: "Remove"))
            }
        } else {
            HStack(spacing: 8) {
                MarkRow(text: text, isDone: isUsable)
                Button("Remove") { state.rows.question = .removeKey }.buttonStyle(PillStyle(seed: "Remove"))
            }
        }
    }

    private func save() {
        guard !draft.isEmpty, check != .running else { return }
        check = .running
        Task { [key = draft] in
            // One that is refused stays in the field, to be corrected, and so does what was typed meanwhile.
            let isSaved = await state.checkAndSaveKey(key)
            if isSaved, draft == key { draft = "" }
            check = isSaved ? .none : .refused
        }
    }

    private func remove() {
        state.rows.question = nil
        state.removeKey()
    }
}
