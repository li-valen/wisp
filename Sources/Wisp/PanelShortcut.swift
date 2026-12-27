import SwiftUI
import WispCanvas
import WispCore

/// The keys to hold, and how to choose others.
struct ShortcutSection: View {
    @ObservedObject var shortcuts: ShortcutStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            row
            switch shortcuts.stage {
            case .resting: resting
            case .choosing: ShortcutChoices(shortcuts: shortcuts)
            case .recording: recording
            }
        }
    }

    private var row: some View {
        HStack(spacing: 8) {
            Text("Shortcut").accessibilityHidden(true)
            keys.frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .ignore).accessibilityLabel("Shortcut").accessibilityValue(spokenKeys)
            if shortcuts.stage == .resting {
                Button("Change", action: shortcuts.change).buttonStyle(PillStyle()).accessibilityLabel("Change the shortcut")
            } else {
                Button("Cancel", action: shortcuts.cancel).buttonStyle(PillStyle())
            }
        }
        // Behind the row, so that a click on Cancel is not one beside it.
        .background {
            if shortcuts.stage == .recording { ShortcutField(onKeys: shortcuts.hear, onLeave: shortcuts.cancel) }
        }
    }

    @ViewBuilder private var keys: some View {
        if shortcuts.stage != .recording {
            KeyCaps(caps: shortcuts.shortcut.caps)
        } else if shortcuts.recorder.held.caps.isEmpty {
            EmptyKeyCap()
        } else {
            KeyCaps(caps: shortcuts.recorder.held.caps, isPressed: true)
        }
    }

    private var spokenKeys: String { shortcuts.stage == .recording ? "Press the new keys" : shortcuts.shortcut.name }

    // MARK: Under the row

    @ViewBuilder private var resting: some View {
        if shortcuts.wasReset {
            ShortcutNote(text: "The saved shortcut could not be read. It is \(shortcuts.shortcut.name) again.")
        }
        if let hint = shortcuts.hint {
            ShortcutNote(text: hint.message)
            if let remedy = hint.remedy {
                Button("Use \(remedy.name)") { shortcuts.choose(remedy) }.buttonStyle(PillStyle(isProminent: true))
            }
        }
        Text("Tap \(shortcuts.shortcut.tapName) twice to open this panel.").panelCaption()
    }

    @ViewBuilder private var recording: some View {
        if let refusal = shortcuts.refusal {
            ShortcutNote(text: refusal.reason)
        } else {
            Text("Hold the keys you want, then let go. Esc cancels.").panelCaption()
        }
    }
}

private extension TalkShortcut {
    var tapName: String { caps.count > 1 ? "\(name) together" : name }
}

/// The ready choices, and a way to press any other keys.
private struct ShortcutChoices: View {
    @ObservedObject var shortcuts: ShortcutStore
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(TalkShortcut.ready, id: \.name, content: choice)
            Button("Press your own", action: shortcuts.record).buttonStyle(PillStyle()).padding(.top, 2)
        }
    }

    private func choice(_ shortcut: TalkShortcut) -> some View {
        let isChosen = shortcut == shortcuts.shortcut
        return Button { shortcuts.choose(shortcut) } label: {
            HStack(spacing: 8) {
                if isChosen {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.plum, Theme.sage)
                } else {
                    Image(systemName: "circle").foregroundStyle(CanvasTheme.resolved(for: scheme).softInk.color)
                }
                KeyCaps(caps: shortcut.caps)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(shortcut == .globe ? "Fn, the Globe key" : shortcut.name)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// Something the user should know, on a slip of apricot marker.
private struct ShortcutNote: View {
    let text: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let theme = CanvasTheme.resolved(for: scheme)
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "exclamationmark.circle").accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(Theme.captionFont.weight(.medium))
        .foregroundStyle(theme.apricot.ink.color)
    }
}

private struct ShortcutNameKey: EnvironmentKey {
    static let defaultValue = TalkShortcut.standard.name
}

extension EnvironmentValues {
    /// The keys to hold, for texts anywhere in the panel.
    var shortcutName: String {
        get { self[ShortcutNameKey.self] }
        set { self[ShortcutNameKey.self] = newValue }
    }
}
