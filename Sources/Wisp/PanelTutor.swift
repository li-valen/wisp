import SwiftUI

/// The two ways to ask for more, there only while something is held back.
struct HintButtons: View {
    let state: AppState
    @ObservedObject var tutor: Tutor

    /// The same as saying it.
    static func askForNext(_ state: AppState) { state.ask("Another hint") }
    static func askForRest(_ state: AppState) { state.ask("Show me") }

    var body: some View {
        if tutor.rungsLeft > 0 {
            HStack(spacing: 8) {
                Text(tutor.rungsLeft == 1 ? "1 more part" : "\(tutor.rungsLeft) more parts").panelCaption()
                Spacer(minLength: 0)
                Button("Another hint") { Self.askForNext(state) }.buttonStyle(PillStyle(isProminent: true, seed: "Another hint"))
                Button("Show me") { Self.askForRest(state) }.buttonStyle(PillStyle(seed: "Show me"))
            }
        }
    }
}
