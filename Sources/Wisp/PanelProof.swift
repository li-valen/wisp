import SwiftUI
import WispCore

/// One line under the model picker, once a proof was checked with the fastest model and for as long as that one is picked.
struct ProofTip: View {
    @ObservedObject var proofs: ProofDesk
    let model: ClaudeModel

    var body: some View {
        if model == .haiku, proofs.hasCheckedWithFast { Text("Deep reads proofs more carefully.").panelCaption() }
    }
}
