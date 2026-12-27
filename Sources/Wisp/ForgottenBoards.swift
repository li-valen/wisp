import SwiftUI
import WispCore

/// What Forget conversation takes away from the shelf, each board as it was until then.
struct ForgottenBoards: Equatable {
    /// Drawn in the conversation.
    let deleted: [ShelfEntry]
    /// Drawn before it and changed in it. These go back to what they were.
    let reverted: [ShelfEntry]
    /// So many questions go with them, if the person keeps those, see `Diary`.
    var questions = 0

    var isEmpty: Bool { deleted.isEmpty && reverted.isEmpty && questions == 0 }

    private var going: [String] {
        [deleted.isEmpty ? nil : Self.boards(deleted.count), questions == 0 ? nil : DiaryWording.count(questions)].compactMap { $0 }
    }

    /// The same in one line, because this stands in the panel nearly all the time.
    var shortWarning: String? {
        let older = reverted.count
        // There is only room for all three in as few words as this.
        if going.count == 2, older > 0 { return "Also deletes \(going.joined(separator: ", ")), resets \(Self.boards(older))." }
        let olderOnes = deleted.isEmpty ? Self.boards(older, "older ") : "\(older) older \(older == 1 ? "one" : "ones")"
        let parts = [going.isEmpty ? nil : "deletes \(going.joined(separator: " and "))", older > 0 ? "resets \(olderOnes)" : nil].compactMap { $0 }
        return parts.isEmpty ? nil : "Also \(parts.joined(separator: " and "))."
    }

    /// Said before it happens. Nil when no board would change and no question would go.
    var warning: String? {
        let older = reverted.count
        let parts = [
            going.isEmpty ? nil : "deletes \(going.joined(separator: " and ")) from this conversation",
            older > 0 ? "puts \(Self.boards(older, "older ")) back as \(older == 1 ? "it was" : "they were")" : nil,
        ].compactMap { $0 }
        guard !parts.isEmpty else { return nil }
        let staying = deleted.isEmpty && reverted.isEmpty ? "" : " Pinned, copied and saved \(questions == 0 ? "ones" : "boards") stay."
        return "Also \(parts.joined(separator: " and ")).\(staying)"
    }

    /// Said afterwards.
    var summary: String {
        let older = reverted.count
        let parts = [
            going.isEmpty ? nil : "\(going.joined(separator: " and ")) deleted",
            older > 0 ? "\(Self.boards(older, "older ")) put back as \(older == 1 ? "it was" : "they were")" : nil,
        ].compactMap { $0 }
        return parts.joined(separator: ", ") + "."
    }

    private static func boards(_ count: Int, _ sort: String = "") -> String { "\(count) \(sort)\(count == 1 ? "board" : "boards")" }
}

/// Stands under Forget conversation while that would take boards or questions along.
struct ForgetWarning: View {
    @ObservedObject var shelf: BoardShelf
    @ObservedObject var diary: Diary

    var body: some View {
        let boards = shelf.forgettable
        Line(boards: ForgottenBoards(deleted: boards.deleted, reverted: boards.reverted, questions: diary.forgettable))
    }

    struct Line: View {
        let boards: ForgottenBoards

        var body: some View {
            if let short = boards.shortWarning, let whole = boards.warning {
                // Only gets smaller with more boards than anybody has in ten answers.
                Text(short).panelCaption().lineLimit(1).minimumScaleFactor(0.88).help(whole).accessibilityLabel(whole)
            }
        }
    }
}

/// What was forgotten just now, and a way back until the panel closes.
struct ForgottenRow: View {
    let summary: String
    let onUndo: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            // A number stays on the line of what it counts.
            Text(summary.replacing(#/(\d) /#) { "\($0.1)\u{00A0}" }).panelCaption().accessibilityLabel(summary)
            Spacer()
            Button("Undo", action: onUndo).buttonStyle(PillStyle(seed: "Undo"))
        }
    }
}
