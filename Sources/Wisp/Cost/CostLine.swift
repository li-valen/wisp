import SwiftUI
import WispCore

/// Under the last answer: how often Claude looked, and what that took. Nothing at all if nothing was counted. How long it took to begin stands behind it.
struct CostLine: View {
    @ObservedObject var record: AnswerRecord

    var body: some View {
        if let cost = record.cost, let words = cost.words() { Text(words).panelCaption().help(record.details ?? "") }
    }
}

extension AnswerRecord {
    /// For whoever rests the pointer on the line.
    var details: String? {
        let sentences = [shownTimes?.words(), cost?.details()].compactMap { $0 }
        return sentences.isEmpty ? nil : sentences.joined(separator: " ")
    }
}
