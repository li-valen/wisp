import SwiftUI

/// What Wisp understands by itself, which nobody would guess. Each of them has to work.
struct SayingsSection: View {
    static let asked = [
        "summarize this page", "check my proof", "copy that as LaTeX", "animate it", "walk me through it", "reopen the kernel board", "hide yourself", "captions off",
    ]
    /// These need no Claude.
    static let doneAtOnce = ["open Notes", "scroll down a bit", "next tab", "click", "type see you at five", "volume 40", "copy your answer", "stop"]
    static let circle = "Circle something while you talk, and “this” means that."

    @Binding var isOpen: Bool

    var body: some View {
        FoldRow(title: "What you can say", isOpen: $isOpen) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 0) {
                    column("Ask", Self.asked)
                    Spacer(minLength: 12)
                    column("Done at once", Self.doneAtOnce)
                }
                Text(Self.circle).panelCaption()
            }
        }
    }

    private func column(_ title: String, _ sayings: [String]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).panelCaption()
            ForEach(sayings, id: \.self) { Text(verbatim: "“\($0)”").font(Theme.captionFont).fixedSize() }
        }
    }
}
