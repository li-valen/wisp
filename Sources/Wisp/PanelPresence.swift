import SwiftUI

/// Under More: whether Wisp opens by itself, and whether it can be seen.
struct PresenceSection: View {
    @ObservedObject var state: AppState
    @ObservedObject private var login: LoginItem

    init(state: AppState) {
        self.state = state
        login = state.loginItem
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            line("Show Wisp beside the pointer", isOn: Binding { !state.isHidden } set: { state.showCompanion($0) })
            line("Open at login", isOn: Binding { login.isOn } set: { login.turn(on: $0) })
            if let note = login.note { hint(note) }
        }
        .onAppear(perform: login.refresh)
    }

    private func line(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) { Text(title).frame(maxWidth: .infinity, alignment: .leading) }.toggleStyle(InkSwitchStyle())
    }

    private func hint(_ note: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(note).panelCaption()
            Spacer()
            Button("Open Settings", action: login.openSettings).buttonStyle(.plain).font(Theme.captionFont).underline()
                .accessibilityLabel("Open the login items in System Settings")
        }
    }
}
