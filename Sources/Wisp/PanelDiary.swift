import SwiftUI

/// The switch for the list of questions, and the way to it. It stands behind More.
struct DiaryRow: View {
    @ObservedObject var diary: Diary
    /// Whether the person is about to turn it off, which deletes what is there.
    @State private var isConfirming: Bool

    /// Of a button. The line below the switch always has it, so nothing moves when a button comes or goes.
    private static let lineHeight: CGFloat = 26

    init(diary: Diary, isConfirming: Bool = false) {
        self.diary = diary
        _isConfirming = State(initialValue: isConfirming)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Toggle(isOn: isOn) { Text("Keep my questions").frame(maxWidth: .infinity, alignment: .leading) }
                .toggleStyle(InkSwitchStyle())
                .help("The last 200 questions with their answers and steps, in a file on this Mac. Of what Wisp typed, only the length is kept.")
            HStack(spacing: 8) { if isConfirming { confirmation } else { summary } }
                .frame(minHeight: Self.lineHeight)
        }
    }

    private var isOn: Binding<Bool> {
        Binding { diary.isOn } set: { wantsOn in
            if wantsOn { diary.turnOn() } else if diary.hasNothing { diary.turnOff() } else { isConfirming.toggle() }
        }
    }

    @ViewBuilder private var summary: some View {
        Text(diary.problem ?? DiaryWording.note(for: diary)).panelCaption()
        Spacer(minLength: 0)
        if diary.isOn { Button("Questions") { diary.onShow?() }.buttonStyle(PillStyle(seed: "Questions")) }
    }

    @ViewBuilder private var confirmation: some View {
        Text(DiaryWording.warning(diary.book.entries.count)).lineLimit(1)
        Spacer(minLength: 0)
        Button("Keep") { isConfirming = false }.buttonStyle(PillStyle(seed: "Keep"))
        Button("Delete") {
            isConfirming = false
            diary.turnOff()
        }
        .buttonStyle(PillStyle(isProminent: true, seed: "Delete"))
    }
}

/// What Forget conversation took away just now, boards and questions together, and the way back until the panel closes.
struct ForgottenNow: View {
    @ObservedObject var shelf: BoardShelf
    @ObservedObject var diary: Diary

    var body: some View {
        if let forgotten = ForgottenBoards(shelf, diary) {
            ForgottenRow(summary: forgotten.summary) {
                shelf.undoForgetting()
                diary.undoForgetting()
            }
        }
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
