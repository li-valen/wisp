import SwiftUI

/// The two ways to ask for more, there only while something is held back.
struct HintButtons: View {
    let state: AppState
    @ObservedObject var tutor: Tutor

    var body: some View {
        if tutor.rungsLeft > 0 {
            HStack(spacing: 8) {
                Text(tutor.rungsLeft == 1 ? "1 more part" : "\(tutor.rungsLeft) more parts").panelCaption()
                Spacer(minLength: 0)
                Button("Another hint") { state.ask("Another hint") }.buttonStyle(PillStyle(isProminent: true))
                Button("Show me") { state.ask("Show me") }.buttonStyle(PillStyle())
            }
        }
    }
}
