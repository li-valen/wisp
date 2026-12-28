import SwiftUI

/// The switch for the list of questions, under More. Turning it off deletes what is there, so it asks first, in the same line.
struct DiaryRow: View {
    @ObservedObject var diary: Diary
    @Binding var isConfirming: Bool

    /// Of a line with a switch. The buttons reach into the gaps above and below it, so nothing moves.
    private static let lineHeight: CGFloat = 17

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Group { if isConfirming { confirmation } else { line } }.frame(height: Self.lineHeight)
            if let problem = diary.problem { Text(problem).panelCaption() }
        }
    }

    private var line: some View {
        Toggle(isOn: isOn) { Text("Keep my questions").frame(maxWidth: .infinity, alignment: .leading) }
            .toggleStyle(InkSwitchStyle())
            .help("The last 200 questions with their answers and steps, in a file on this Mac. Of what Wisp typed, only the length is kept. "
                + "With this off, Wisp forgets them when it quits.")
    }

    private var isOn: Binding<Bool> {
        Binding { diary.isOn } set: { wantsOn in
            if wantsOn { diary.turnOn() } else if diary.hasNothing { diary.turnOff() } else { isConfirming = true }
        }
    }

    private var confirmation: some View {
        HStack(spacing: 8) {
            Text(DiaryWording.warning(diary.book.entries.count)).lineLimit(1)
            Spacer(minLength: 0)
            Button("Keep") { isConfirming = false }.buttonStyle(PillStyle(seed: "Keep"))
            Button("Delete") {
                isConfirming = false
                diary.turnOff()
            }
            .buttonStyle(PillStyle(isProminent: true, seed: "Delete"))
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

extension ForgottenBoards {
    @MainActor
    init?(_ shelf: BoardShelf, _ diary: Diary) {
        self.init(deleted: shelf.forgotten?.deleted ?? [], reverted: shelf.forgotten?.reverted ?? [], questions: diary.forgotten.count)
        if isEmpty { return nil }
    }
}

/// Stands under the question field while a question from the list is in it instead of what the person was writing.
struct PutAsideRow: View {
    @ObservedObject var typed: TypedQuestion

    var body: some View {
        if let last = typed.aside.last {
            HStack(alignment: .firstTextBaseline) {
                Text("Put aside: \(last)").panelCaption().lineLimit(1).truncationMode(.tail)
                Spacer()
                Button("Undo", action: typed.takeBack).buttonStyle(PillStyle(seed: "Undo")).accessibilityLabel("Put your text back into the field")
            }
        }
    }
}
