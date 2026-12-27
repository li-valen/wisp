import SwiftUI

/// The two ways to ask for more, there only while something is held back.
struct HintButtons: View {
    let state: AppState
    @ObservedObject var tutor: Tutor

    static func count(_ offer: Tutor.Offer) -> String {
        if offer.isOnlySolution { return "The solution is left" }
        return offer.left == 1 ? "1 more hint" : "\(offer.left) more hints"
    }

    var body: some View {
        if tutor.offer.left > 0 {
            HStack(spacing: 8) {
                Text(Self.count(tutor.offer)).panelCaption()
                Spacer(minLength: 0)
                if !tutor.offer.isOnlySolution {
                    Button("Another hint") { state.pressedForMore(all: false) }.buttonStyle(PillStyle(isProminent: true, seed: "Another hint"))
                }
                Button("Show me") { state.pressedForMore(all: true) }
                    .buttonStyle(PillStyle(isProminent: tutor.offer.isOnlySolution, seed: "Show me"))
            }
        }
    }
}
