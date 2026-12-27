import SwiftUI

/// What the person asked, as Wisp understood it, above the answer. Two lines, because the answer matters more. The rest is
/// in the tooltip.
struct AskedQuestion: View {
    let words: String

    var body: some View {
        if !words.isEmpty { Text(verbatim: "“\(words)”").panelCaption().lineLimit(2).help(words) }
    }
}
