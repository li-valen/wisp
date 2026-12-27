import SwiftUI

/// What the user can turn off.
struct SwitchesSection: View {
    @AppStorage private var hasSounds: Bool
    @AppStorage private var hasDrawings: Bool

    init(defaults: UserDefaults) {
        _hasSounds = AppStorage(wrappedValue: true, Switch.sounds.rawValue, store: defaults)
        _hasDrawings = AppStorage(wrappedValue: true, Switch.drawings.rawValue, store: defaults)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            row(.sounds, isOn: $hasSounds)
            row(.drawings, isOn: $hasDrawings)
        }
    }

    private func row(_ name: Switch, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) { Text(name.title).frame(maxWidth: .infinity, alignment: .leading) }
            .toggleStyle(.switch)
            .controlSize(.mini)
    }
}
