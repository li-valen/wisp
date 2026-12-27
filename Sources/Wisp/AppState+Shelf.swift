import AppKit
import WispCanvas
import WispCore

/// What the shelf does with the boards on the screen, and what the user can ask of it.
extension AppState {
    static let boardFolderKey = "boardFolder"
    /// macOS does not guard this folder, so nothing is asked.
    static let standardBoardFolder = URL.picturesDirectory.appending(path: "Wisp", directoryHint: .isDirectory)

    /// Where saved pictures go. The user can pick another folder in the panel.
    var boardFolder: URL {
        get { defaults.string(forKey: Self.boardFolderKey).map { URL(filePath: $0, directoryHint: .isDirectory) } ?? Self.standardBoardFolder }
        set { defaults.set(newValue.path, forKey: Self.boardFolderKey) }
    }

    func connectShelf() {
        drawings.onKeep = { [weak self] in self?.keep($0) }
        drawings.onExport = { [weak self] in await self?.export($0, $1) }
    }

    /// With the switch off nothing is written, not even a change of a board that is there already.
    private func keep(_ boards: [OpenBoard]) {
        guard Switch.boards.isOn(in: defaults) else { return }
        boards.forEach { shelf.keep(ShelfEntry($0)) }
    }

    /// Forgets the boards of the conversation, but not those that the user pinned, copied or saved.
    func forgetBoards() {
        drawings.forget()
        shelf.forgetConversation()
    }

    // MARK: - Finding

    /// Opens the shelf or a board on it when that is all the user asks for, and returns false for a question to Claude.
    func shelfAnswers(_ sentence: String) -> Bool {
        guard let request = ShelfPhrase(sentence) else { return false }
        let found: [ShelfEntry]
        switch request {
        case .showAll: found = []
        case .bringBackLast: found = Array(shelf.entries.filter { entry in !drawings.boards.contains { $0.id == entry.id } }.prefix(1))
        case let .bringBack(name): found = ShelfSearch.best(for: name, in: shelf.entries)
        }
        guard request == .showAll || !found.isEmpty else { return false }
        cancel()
        if found.count == 1, reopen(found[0]) { return true }
        if case let .bringBack(name) = request { shelf.onShow?(name) } else { shelf.onShow?("") }
        return true
    }

    /// Puts a board back on the screen. False when its file holds nothing that can be drawn.
    @discardableResult
    func reopen(_ entry: ShelfEntry) -> Bool {
        let board = entry.board
        guard board.hasContent else { return false }
        drawings.open(board, id: entry.id, isPinned: entry.isPinned)
        Announcer.announce("Opened the board \(entry.title)")
        return true
    }

    // MARK: - Deleting

    /// Deletes boards from the shelf, and takes them off the screen, or their next change would bring them back.
    func deleteBoard(_ id: ShelfEntry.ID) {
        drawings.discard(id)
        shelf.remove([id])
    }

    func deleteAllBoards() {
        drawings.boards.map(\.id).forEach(drawings.discard)
        shelf.removeAll()
    }

    // MARK: - Copying and saving

    /// Copies or saves a board as it is on the screen. Returns what went wrong, in words for the user.
    func export(_ open: OpenBoard, _ way: BoardExport.Way) async -> String? {
        let entry = shelf.entries.first { $0.id == open.id } ?? ShelfEntry(open)
        return await export(BoardSheet(title: entry.title, date: entry.date, laidOut: open.laidOut, paper: open.paper), of: open.id, way)
    }

    /// Copies or saves a board from the shelf, laid out as it would open now.
    func export(_ entry: ShelfEntry, _ way: BoardExport.Way) async -> String? {
        if let open = drawings.boards.first(where: { $0.id == entry.id }) { return await export(open, way) }
        let room = drawings.room
        let sheet = await Task.detached(priority: .userInitiated) {
            let (laidOut, paper) = BoardSizing.sheet(of: entry.board, in: room)
            return BoardSheet(title: entry.title, date: entry.date, laidOut: laidOut, paper: paper)
        }.value
        return await export(sheet, of: entry.id, way)
    }

    private func export(_ sheet: BoardSheet, of id: ShelfEntry.ID, _ way: BoardExport.Way) async -> String? {
        let folder = boardFolder
        do {
            // Drawing and packing takes a tenth of a second, which would stop everything that moves.
            if way == .copy {
                let (png, pdf) = try await Task.detached(priority: .userInitiated) { (try BoardExport.png(sheet), try BoardExport.pdf(sheet)) }.value
                try BoardExport.copy(png: png, pdf: pdf, to: shelf.clipboard)
            } else {
                try await Task.detached(priority: .userInitiated) { _ = try BoardExport.save(sheet, as: way, in: folder) }.value
            }
            shelf.hold(id)
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}
