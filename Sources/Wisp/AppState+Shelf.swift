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

    /// A folder as people know it: "~/Pictures/Wisp".
    static func shortPath(_ folder: String) -> String { (folder as NSString).abbreviatingWithTildeInPath }

    func connectShelf() {
        drawings.onKeep = { [weak self] in self?.keep($0) }
        drawings.onExport = { [weak self] in await self?.export($0, $1) }
    }

    /// With the switch off nothing is written, not even a change of a board that is there already. Whether that one is pinned
    /// still counts when the conversation is forgotten.
    private func keep(_ boards: [OpenBoard]) {
        let isKeeping = Switch.boards.isOn(in: defaults)
        for board in boards {
            if isKeeping, mayKeep(board) { shelf.keep(ShelfEntry(board)) } else { shelf.notePin(of: board.id, board.isPinned) }
        }
    }

    /// Nobody expects a password in a file that they have only had shown to them. Whoever pins that board wants it kept.
    private func mayKeep(_ board: OpenBoard) -> Bool { board.isPinned || !BoardText.lines(of: board.board).contains(where: Secrets.isShown) }

    /// Forgets the boards of the conversation, but not those that the user pinned, copied or saved. Pinned ones also stay open.
    func forgetBoards() {
        drawings.forget()
        shelf.forgetConversation()
        if let forgotten = ForgottenBoards(shelf, diary) { Announcer.announce(forgotten.summary) }
    }

    // MARK: - Finding

    /// Opens the shelf or a board on it when that is all the user asks for. Returns nil for a question to Claude.
    func shelfAnswer(to sentence: Sentence) -> OwnAnswer? {
        guard let request = ShelfPhrase(sentence.text) else { return nil }
        let (found, search) = boards(for: request)
        guard request == .showAll || !found.isEmpty else { return nil }
        cancel()
        drawings.lookAway()
        if found.count == 1, reopen(found[0]) { return .done }
        shelf.onShow?(search)
        return .done
    }

    /// "Close the board": the one that they point at, or else the last one that is not pinned. Nil without one.
    func closeAnswer(to sentence: Sentence) -> OwnAnswer? {
        guard let wish = CloseWords.wish(in: sentence.text), let board = boardToClose(sentence) else { return nil }
        cancel()
        switch wish {
        case .board: drawings.close(board.id)
        case .all: drawings.closeLooseBoards()
        }
        return .done
    }

    func boardToClose(_ sentence: Sentence) -> OpenBoard? {
        guard !sentence.isAboutScreen else { return nil }
        return sentence.board ?? drawings.lastLooseBoard ?? drawings.boards.last { !$0.isPinned }
    }

    /// The boards that fit equally well, and what finds them on the shelf.
    private func boards(for request: ShelfPhrase) -> (found: [ShelfEntry], search: String) {
        switch request {
        case .showAll: return ([], "")
        case let .bringBack(name): return (ShelfSearch.best(for: name, in: shelf.entries), name)
        case let .bringBackAnything(name):
            let found = ShelfSearch.worded(name, in: shelf.entries)
            return (found.isEmpty ? closedText(called: name) : found, name)
        case let .open(name): return (ShelfSearch.titled(name, in: shelf.entries), name)
        case let .bringBackLast(kind): return (lastBoard(kind: kind, in: shelf.entries), "")
        // "It" may be a window that was closed. Only a board that was closed, too, can be meant.
        case .bringBackClosed: return (lastBoard(in: shelf.entries.filter { drawings.closedIDs.contains($0.id) }), "")
        }
    }

    private func lastBoard(kind: String? = nil, in entries: [ShelfEntry]) -> [ShelfEntry] {
        let last = ShelfSearch.last(kind: kind, in: entries, open: drawings.boards.map(\.id), closed: drawings.closedIDs)
        return [last].compactMap { $0 }
    }

    /// Puts a board back on the screen, or shows where it is. False when its file holds nothing that can be drawn.
    @discardableResult
    func reopen(_ entry: ShelfEntry) -> Bool {
        let board = entry.board
        guard board.hasContent else { return false }
        defer {
            drawings.look(at: entry.id)
            drawings.that.broughtBack = entry.id
        }
        if drawings.open(board, id: entry.id, isPinned: entry.isPinned, lostLines: entry.lostLines, continues: entry.continues) {
            openRest(of: entry)
            Announcer.announce("Opened the board \(entry.title)")
        } else if let open = drawings.boards.first(where: { $0.id == entry.id }) {
            pointOut(open)
            Announcer.announce("The board \(entry.title) is open already")
        }
        return true
    }

    // MARK: - Deleting

    /// Deletes a board from the shelf, and takes it off the screen, or its next change would bring it back.
    func deleteBoard(_ id: ShelfEntry.ID) {
        drawings.discard(id)
        shelf.delete(id)
    }

    func deleteAllBoards() {
        drawings.boards.map(\.id).forEach(drawings.discard)
        shelf.removeAll()
    }

    // MARK: - Copying and saving

    /// Copies or saves a board from the shelf, laid out as it would open now.
    func export(_ entry: ShelfEntry, _ way: BoardExport.Way) async -> String? {
        if way == .copy, entry.page != nil { return copyText(of: ContinuedText.sheets(of: entry, among: shelf.entries)) }
        if let open = drawings.boards.first(where: { $0.id == entry.id }) { return await export(open, way) }
        let room = BoardRoom(on: drawings.room)
        let board = await Task.detached(priority: .userInitiated) {
            let board = entry.board
            let (laidOut, paper) = BoardSizing.sheet(of: board, in: room)
            return OpenBoard(id: entry.id, board: board, laidOut: laidOut, paper: paper, room: room, frame: .zero, lostLines: entry.lostLines)
        }.value
        return await export(board, way)
    }

    /// Copies or saves a board as it is on the screen. Returns what went wrong or what is missing, in words for the user.
    func export(_ open: OpenBoard, _ way: BoardExport.Way) async -> String? {
        guard way != .latex else {
            let copy = copyLaTeX(of: [open])
            return copy.isWhole ? nil : copy.words
        }
        if way == .copy, open.board.page != nil { return copyText(of: ContinuedText.sheets(of: open, among: drawings.boards)) }
        let entry = shelf.entries.first { $0.id == open.id } ?? ShelfEntry(open)
        let sheet = BoardSheet(title: entry.title, date: entry.date, laidOut: open.laidOut, paper: open.paperOfFile, moment: drawings.motion.player(for: open.id)?.pausedAt)
        let folder = boardFolder
        do {
            // Drawing and packing takes a tenth of a second, which would stop everything that moves.
            if way == .copy {
                let (png, pdf) = try await Task.detached(priority: .userInitiated) { (try BoardExport.png(sheet), try BoardExport.pdf(sheet)) }.value
                guard clipboard.write(png: png, pdf: pdf) else { throw BoardExport.Failure.noClipboard }
            } else {
                try await Task.detached(priority: .userInitiated) { _ = try BoardExport.save(sheet, as: way, in: folder) }.value
            }
            // All of a text stays, also when only one of its sheets was saved.
            let sheets = ContinuedText.sheets(of: entry, among: shelf.entries).map(\.id)
            Set(sheets + [open.id]).forEach(shelf.hold)
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}
