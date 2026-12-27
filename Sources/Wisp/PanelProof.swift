import SwiftUI
import WispCore

/// One line under the model picker, while a proof is checked with the fastest model.
struct ProofTip: View {
    @ObservedObject var proofs: ProofDesk
    let model: ClaudeModel

    var body: some View {
        if model == .haiku, proofs.hasCheckedWithFast { Text("Deep reads proofs more carefully.").panelCaption() }
    }
}
