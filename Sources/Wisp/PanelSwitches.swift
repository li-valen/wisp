import SwiftUI

/// What the user can turn on and off, one line for each. A new `Switch` gets its line here by itself.
struct SwitchesSection: View {
    let defaults: UserDefaults

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Switch.allCases, id: \.self) { SwitchRow($0, defaults: defaults) }
        }
    }
}

private struct SwitchRow: View {
    private let title: String
    @AppStorage private var isOn: Bool

    init(_ name: Switch, defaults: UserDefaults) {
        title = name.title
        _isOn = AppStorage(wrappedValue: Switch.isOnAtFirst, name.rawValue, store: defaults)
    }

    var body: some View {
        Toggle(isOn: $isOn) { Text(title).frame(maxWidth: .infinity, alignment: .leading) }
            .toggleStyle(InkSwitchStyle())
    }
}
