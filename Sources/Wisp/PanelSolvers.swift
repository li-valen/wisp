import ReflexCore
import SwiftUI

/// The solvers that Wisp has kept for games and puzzles, under More, each with a button that deletes it. Not there as long as there is none.
struct SolversSection: View {
    @ObservedObject var solvers: Solvers
    @Binding var isOpen: Bool

    static let tip = "Claude wrote these on this Mac. They are tried out again each time before they play."

    var body: some View {
        Group {
            if !solvers.kept.isEmpty {
                FoldRow(title: "Games and puzzles", note: "\(solvers.kept.count)", tip: Self.tip, isOpen: $isOpen) {
                    VStack(alignment: .leading, spacing: 6) { ForEach(solvers.kept, id: \.name, content: row) }
                }
            }
        }
        .onAppear(perform: solvers.look)
    }

    private func row(_ solver: KeptSolver) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(verbatim: solver.name).frame(maxWidth: .infinity, alignment: .leading)
            Button("Delete") { solvers.delete(solver) }.buttonStyle(.plain).font(Theme.captionFont).underline().accessibilityLabel("Delete the solver for \(solver.name)")
        }
    }
}
