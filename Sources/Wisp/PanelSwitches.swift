import SwiftUI

/// What the user can turn off, and how to get back to the panel when the menu bar has no room for the icon.
struct SwitchesSection: View {
    @AppStorage private var hasSounds: Bool
    @AppStorage private var hasDrawings: Bool
    private let isShortcutOn: Bool

    init(defaults: UserDefaults, isShortcutOn: Bool) {
        self.isShortcutOn = isShortcutOn
        _hasSounds = AppStorage(wrappedValue: true, Switch.sounds.rawValue, store: defaults)
        _hasDrawings = AppStorage(wrappedValue: true, Switch.drawings.rawValue, store: defaults)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            row(.sounds, isOn: $hasSounds)
            row(.drawings, isOn: $hasDrawings)
            Text(Self.wayBack(isShortcutOn: isShortcutOn)).panelCaption()
        }
    }

    /// How to open the panel without its icon. The double tap only works while the shortcut does.
    static func wayBack(isShortcutOn: Bool) -> String {
        isShortcutOn
            ? "Tap Control and Option together twice to open this panel."
            : "To open this panel without its icon, open Wisp again from Applications."
    }

    private func row(_ name: Switch, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) { Text(name.title).frame(maxWidth: .infinity, alignment: .leading) }
            .toggleStyle(InkSwitchStyle())
    }
}
