import SwiftUI
import WispCore

/// Under the model picker, while a proof is checked with the fastest model.
struct ProofTip: View {
    @ObservedObject var proofs: ProofDesk
    let model: ClaudeModel

    var body: some View {
        if let tip = proofs.tip(whileOn: model) { Text(tip).panelCaption() }
    }
}
