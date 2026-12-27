import SwiftUI

/// The words that `WrittenVoice` puts up, on the paper of every label, in the stage around the companion.
struct WrittenSlip: View {
    struct Look: Equatable {
        let slip: WrittenVoice.Slip
        let spot: WrittenPlace.Spot
    }

    let look: Look?

    var body: some View {
        ZStack {
            // Without its identity, SwiftUI would stretch one sentence into the next.
            if let look { paper(look.slip).offset(look.spot.offset).id(look.slip.id).transition(.opacity) }
        }
        .animation(.easeOut(duration: 0.15), value: look?.slip.id)
    }

    /// The person's own words are in the softer ink. They are no answer.
    private func paper(_ slip: WrittenVoice.Slip) -> some View {
        Text(verbatim: slip.text.lines.joined(separator: "\n"))
            .font(Font(SlipText.font))
            .foregroundStyle(slip.isQuestion ? Theme.ink.softInk.color : Theme.plum)
            .fixedSize()
            .frame(width: slip.text.size.width - PaperSlip.padding.width * 2, alignment: .leading)
            .frame(width: slip.text.size.width, height: slip.text.size.height)
            .background { PaperSlip() }
    }
}
