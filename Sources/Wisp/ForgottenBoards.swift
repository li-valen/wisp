import SwiftUI
import WispCore

/// What Forget conversation takes away from the shelf, each board as it was until then.
struct ForgottenBoards: Equatable {
    /// Drawn in the conversation.
    let deleted: [ShelfEntry]
    /// Drawn before it and changed in it. These go back to what they were.
    let reverted: [ShelfEntry]

    var isEmpty: Bool { deleted.isEmpty && reverted.isEmpty }

    /// Said before it happens. Nil when no board would change.
    var warning: String? {
        let (gone, older) = (deleted.count, reverted.count)
        let parts = [
            gone > 0 ? "deletes \(Self.boards(gone)) from this conversation" : nil,
            older > 0 ? "puts \(Self.boards(older, "older ")) back as \(older == 1 ? "it was" : "they were")" : nil,
        ].compactMap { $0 }
        return parts.isEmpty ? nil : "Also \(parts.joined(separator: " and ")). Pinned, copied and saved ones stay."
    }

    /// Said afterwards.
    var summary: String {
        let (gone, older) = (deleted.count, reverted.count)
        let parts = [
            gone > 0 ? "\(Self.boards(gone)) deleted" : nil,
            older > 0 ? "\(Self.boards(older, "older ")) put back as \(older == 1 ? "it was" : "they were")" : nil,
        ].compactMap { $0 }
        return parts.joined(separator: ", ") + "."
    }

    private static func boards(_ count: Int, _ sort: String = "") -> String { "\(count) \(sort)\(count == 1 ? "board" : "boards")" }
}

/// Stands under Forget conversation while that would take boards along.
struct ForgetWarning: View {
    @ObservedObject var shelf: BoardShelf

    var body: some View {
        if let warning = shelf.forgettable.warning { Text(warning).panelCaption() }
    }
}

/// What was forgotten just now, and a way back until the panel closes.
struct ForgottenRow: View {
    let summary: String
    let onUndo: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(summary).panelCaption()
            Spacer()
            Button("Undo", action: onUndo).buttonStyle(PillStyle(seed: "Undo"))
        }
    }
}
