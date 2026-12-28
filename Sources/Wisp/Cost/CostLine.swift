import SwiftUI
import WispCore

/// Under the last answer: how often Claude looked, and what that took. Nothing at all if nothing was counted.
struct CostLine: View {
    @ObservedObject var record: AnswerRecord

    var body: some View {
        if let cost = record.cost, let words = cost.words() { Text(words).panelCaption().help(cost.details() ?? "") }
    }
}
