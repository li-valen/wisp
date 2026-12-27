import SwiftUI

/// What the user can turn off, and how to get back to the panel when the menu bar has no room for the icon.
struct SwitchesSection: View {
    @AppStorage private var hasSounds: Bool
    @AppStorage private var hasDrawings: Bool
    @AppStorage private var hasHintsFirst: Bool

    init(defaults: UserDefaults) {
        _hasSounds = AppStorage(wrappedValue: true, Switch.sounds.rawValue, store: defaults)
        _hasDrawings = AppStorage(wrappedValue: true, Switch.drawings.rawValue, store: defaults)
        _hasHintsFirst = AppStorage(wrappedValue: Switch.hintsFirst.isOnAtFirst, Switch.hintsFirst.rawValue, store: defaults)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            row(.sounds, isOn: $hasSounds)
            row(.drawings, isOn: $hasDrawings)
            row(.hintsFirst, isOn: $hasHintsFirst)
            Text("Tap Control and Option together twice to open this panel.").panelCaption()
        }
    }

    private func row(_ name: Switch, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) { Text(name.title).frame(maxWidth: .infinity, alignment: .leading) }
            .toggleStyle(.switch)
            .controlSize(.mini)
    }
}
