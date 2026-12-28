import WispCanvas
import WispCore

/// Texts that were closed: found by what people call them, and opened with all their sheets.
extension AppState {
    /// "Bring back the reply", when no board has that word on it: the last text that was closed since Wisp started, or
    /// one of the conversation that goes on from before. A list has to have points or steps. In an editor the same words are about something else,
    /// so a text from another day does not count.
    func closedText(called name: String) -> [ShelfEntry] {
        guard let kind = ShelfPhrase.TextKind(name) else { return [] }
        let texts = shelf.entries.filter { entry in
            guard entry.isText, drawings.closedIDs.contains(entry.id) || isFromRecalledTalk(entry) else { return false }
            return kind == .any || entry.page?.lines.contains { kind.fits($0.content.kind) } == true
        }
        let last = ShelfSearch.last(kind: nil, in: texts, open: drawings.boards.map(\.id), closed: drawings.closedIDs)
        return [last].compactMap { $0 }
    }

    /// The other sheets of a text that was opened again.
    func openRest(of entry: ShelfEntry) {
        for sheet in ContinuedText.sheets(of: entry, among: shelf.entries) where sheet.id != entry.id {
            drawings.open(sheet.board, id: sheet.id, isPinned: sheet.isPinned, lostLines: sheet.lostLines, continues: sheet.continues)
        }
    }
}

private extension ShelfPhrase.TextKind {
    func fits(_ kind: TextLine.Kind) -> Bool {
        switch (self, kind) {
        case (_, .step), (.list, .point), (.any, _): true
        default: false
        }
    }
}
