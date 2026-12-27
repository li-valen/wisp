import SwiftUI

/// Under More: copies what is needed to find out why something does not work.
struct ReportRow: View {
    enum Outcome { case none, copied, failed }

    let state: AppState
    @State var outcome = Outcome.none

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(words).panelCaption()
            Spacer()
            Button("Copy a report") { outcome = state.copyReport() ? .copied : .failed }
                .buttonStyle(.plain).font(Theme.captionFont).underline().help(Report.contents)
        }
    }

    private var words: String {
        switch outcome {
        case .none: "Something not working?"
        case .copied: "Copied. Paste it anywhere."
        case .failed: "It could not be copied."
        }
    }
}
