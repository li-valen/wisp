import SwiftUI

/// The two ways to ask for more, there only while something is held back.
struct HintButtons: View {
    let state: AppState
    @ObservedObject var tutor: Tutor

    /// The last hint is all that is left, so there is nothing to choose.
    static func isLast(_ offer: Tutor.Offer) -> Bool { offer == .init(left: 1) }

    static func count(_ offer: Tutor.Offer) -> String { offer.left == 1 ? "1 more hint" : "\(offer.left) more hints" }

    var body: some View {
        if tutor.offer.left > 0 {
            HStack(spacing: 8) {
                Text(Self.count(tutor.offer)).panelCaption()
                Spacer(minLength: 0)
                if !Self.isLast(tutor.offer) {
                    Button("Another hint") { state.pressedForMore(all: false) }.buttonStyle(PillStyle(isProminent: true, seed: "Another hint"))
                }
                Button("Show me") { state.pressedForMore(all: true) }
                    .buttonStyle(PillStyle(isProminent: Self.isLast(tutor.offer), seed: "Show me"))
            }
        }
    }
}
