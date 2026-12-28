import Foundation
import WispCore

/// Keeps the boards that Wisp drew: in memory to be found at once, and one small file for each in a folder.
///
/// Files are read and written one after the other, off the main thread. Without a folder nothing is written, which is what
/// tests get unless they name one.
@MainActor
final class BoardShelf: ObservableObject {
    static let mostBoards = 500
    static let standardFolder = URL.applicationSupportDirectory.appending(path: "Wisp/boards", directoryHint: .isDirectory)

    /// Newest first.
    @Published private(set) var entries: [ShelfEntry] = []
    /// Files that are damaged or from a later Wisp. They are left alone.
    @Published private(set) var unreadable = 0
    /// Why the last board could not be written or deleted, or nil when all is well.
    @Published private(set) var problem: String?
    @Published private(set) var isLoaded = false
    /// What Forget conversation took away last, for as long as it can be put back.
    @Published private(set) var forgotten: ForgottenBoards?
    /// What was deleted one by one since the last question, the last one at the end. All of it can still be put back.
    @Published private(set) var deletedBoards: [ShelfEntry] = []

    /// Opens the shelf with something in its search field.
    var onShow: ((String) -> Void)?
    /// Whether a board goes with the conversation from now on: it was drawn for it, or it was copied or saved and stays.
    var onBelonging: ((ShelfEntry.ID, Bool) -> Void)?

    private let files: ShelfFiles?
    /// The boards that were made in this conversation, with the number of the last answer that drew on them.
    @Published private var made: [ShelfEntry.ID: Int] = [:]
    /// Those that were copied or saved in it.
    @Published private var held: Set<ShelfEntry.ID> = []
    /// Older boards that this conversation changed, as they were before it.
    @Published private var earlier: [ShelfEntry.ID: (entry: ShelfEntry, answer: Int)] = [:]
    /// How many answers there were.
    private var answers = 0
    /// Pinned or unpinned while nothing may be written, so that the file does not know.
    private var unwritten: Set<ShelfEntry.ID> = []
    /// What was deleted before the files were read.
    private var deleted: Set<ShelfEntry.ID> = []

    init(folder: URL? = nil) {
        files = folder.map(ShelfFiles.init)
        isLoaded = files == nil
        files?.run({ try $0.load() }, then: { [weak self] result in self?.finishLoading(result) })
    }

    private func finishLoading(_ result: Result<ShelfFiles.Contents, Error>) {
        guard !isLoaded else { return }  // everything was deleted meanwhile
        isLoaded = true
        switch result {
        case let .success(found):
            let known = Set(entries.map(\.id)).union(deleted)
            entries = Self.sorted(entries + found.entries.filter { !known.contains($0.id) })
            unreadable = found.unreadable
        case let .failure(error):
            problem = "Wisp could not read your boards. \(error.localizedDescription)"
        }
    }

    // MARK: - Keeping

    /// Puts a board on the shelf, or brings the one that is there up to date. Its day only changes with its drawing.
    func keep(_ entry: ShelfEntry) {
        let old = entries.first { $0.id == entry.id }
        let new = old.map { entry.isSameDrawing(as: $0) ? entry.dated($0.date) : entry } ?? entry
        guard new != old || unwritten.contains(new.id) else { return }
        note(new, after: old)
        put(new)
    }

    /// Remembers which answer drew this. A pin draws nothing.
    private func note(_ new: ShelfEntry, after old: ShelfEntry?) {
        guard let old else { return drew(new.id) }
        guard !new.isSameDrawing(as: old) else { return }
        if made[old.id] == nil { earlier[old.id] = (earlier[old.id]?.entry ?? old, answers) } else { drew(old.id) }
    }

    private func drew(_ id: ShelfEntry.ID) {
        made[id] = answers
        if !held.contains(id) { onBelonging?(id, true) }
    }

    /// From before Wisp was started again: the boards of a conversation that goes on, each with the number of the answer that drew on it last.
    func recall(_ boards: [ShelfEntry.ID: Int], after answers: Int) { (made, self.answers) = (boards, answers) }

    /// An answer became part of the conversation, which remembers so many and no more. A board from one that is forgotten by now belongs
    /// to no conversation any more, or Forget conversation would delete what was drawn days ago.
    func answerEnded() {
        answers += 1
        let oldest = answers - Conversation.limit
        if made.contains(where: { $0.value < oldest }) { made = made.filter { $0.value >= oldest } }
        if earlier.contains(where: { $0.value.answer < oldest }) { earlier = earlier.filter { $0.value.answer >= oldest } }
    }

    /// Remembers whether a board is pinned without writing it down.
    func notePin(of id: ShelfEntry.ID, _ isPinned: Bool) {
        guard entries.contains(where: { $0.id == id && $0.isPinned != isPinned }) else { return }
        unwritten.insert(id)
        entries = entries.map { $0.id == id ? $0.pinned(isPinned) : $0 }
    }

    /// Puts back what was deleted a moment ago. A board of this conversation then stays, also when that is forgotten.
    func restore(_ entry: ShelfEntry) {
        if made[entry.id] != nil { hold(entry.id) }
        put(entry)
    }

    /// Deletes one board at the user's wish. It can be put back until the next question.
    func delete(_ id: ShelfEntry.ID) {
        guard let entry = entries.first(where: { $0.id == id }) else { return }
        remove([id])
        deletedBoards += [entry]
    }

    /// Puts back the board that was deleted last. The one before it is next.
    func undoDeleting() {
        guard let last = deletedBoards.last else { return }
        deletedBoards = deletedBoards.dropLast()
        restore(last)
    }

    /// Lets go of what was deleted. After this it is gone from memory, too.
    func endUndoDeleting() {
        if !deletedBoards.isEmpty { deletedBoards = [] }
    }

    private func put(_ entry: ShelfEntry) {
        deleted.remove(entry.id)
        unwritten.remove(entry.id)
        entries = Self.sorted(entries.filter { $0.id != entry.id } + [entry])
        change("kept") { try $0.write(entry) }
        remove(ShelfEntry.excess(in: entries, over: Self.mostBoards, sparing: entry.id))
    }

    private static func sorted(_ entries: [ShelfEntry]) -> [ShelfEntry] { entries.sorted { $0.date > $1.date } }

    /// The user copied or saved this board, so it stays when the conversation is forgotten.
    func hold(_ id: ShelfEntry.ID) {
        held.insert(id)
        onBelonging?(id, false)
    }

    // MARK: - Forgetting

    func remove(_ ids: [ShelfEntry.ID]) {
        guard !ids.isEmpty else { return }
        entries = entries.filter { !ids.contains($0.id) }
        if !isLoaded { deleted.formUnion(ids) }
        change("deleted") { files in try ids.forEach(files.delete) }
    }

    /// What `forgetConversation()` would take away now: nothing that the user pinned, copied or saved.
    var forgettable: ForgottenBoards {
        let ours = entries.filter { made[$0.id] != nil || earlier[$0.id] != nil }
        // A text stays or goes with all of its sheets.
        let loose = ours.filter { !ContinuedText.sheets(of: $0, among: entries).contains { $0.isPinned || held.contains($0.id) } }
        return ForgottenBoards(deleted: loose.filter { made[$0.id] != nil }, reverted: loose.filter { earlier[$0.id] != nil })
    }

    /// Removes what the conversation drew, and what it added to older boards.
    func forgetConversation() {
        let boards = forgettable
        remove(boards.deleted.map(\.id))
        boards.reverted.compactMap { earlier[$0.id]?.entry.pinned(false) }.forEach(put)
        (made, held, earlier) = ([:], [], [:])
        forgotten = boards.isEmpty ? nil : boards
        endUndoDeleting()
    }

    /// Puts all of that back. From then on it belongs to no conversation.
    func undoForgetting() {
        guard let boards = forgotten else { return }
        (boards.deleted + boards.reverted).forEach(put)
        forgotten = nil
    }

    /// Lets go of what was forgotten. After this it is gone from memory, too.
    func endUndo() {
        if forgotten != nil { forgotten = nil }
    }

    /// Removes every board, and the files that could not be read.
    func removeAll() {
        (entries, unreadable, isLoaded, forgotten, deletedBoards) = ([], 0, true, nil, [])
        change("deleted") { try $0.deleteAll() }
    }

    // MARK: - Files

    private func change(_ what: String, _ work: @escaping @Sendable (ShelfFiles) throws -> Void) {
        files?.run(work) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success: if problem != nil { problem = nil }
            case let .failure(error): problem = "A board could not be \(what). \(error.localizedDescription)"
            }
        }
    }

    /// Returns when everything is written. Call it before quitting.
    func settle() async { await files?.settle() }
}

/// The folder with the files, one for each board, named after its id.
///
/// Everything happens on one queue, in the order it was asked for.
final class ShelfFiles: Sendable {
    struct Contents: Sendable {
        let entries: [ShelfEntry]
        let unreadable: Int
    }

    private static let type = "json"
    private let folder: URL
    private let queue = DispatchQueue(label: "com.valen.wisp.shelf", qos: .userInitiated)

    init(folder: URL) { self.folder = folder }

    func run<T: Sendable>(_ work: @escaping @Sendable (ShelfFiles) throws -> T, then: @escaping @MainActor @Sendable (Result<T, Error>) -> Void) {
        queue.async {
            let result = Result { try work(self) }
            DispatchQueue.main.async { then(result) }
        }
    }

    func settle() async {
        await withCheckedContinuation { done in queue.async { done.resume() } }
    }

    // MARK: On the queue

    /// Reads everything there is. A file that cannot be read never keeps the others from loading.
    func load() throws -> Contents {
        let read = try all().map(Self.entry)
        return Contents(entries: read.compactMap { $0 }, unreadable: read.filter { $0 == nil }.count)
    }

    /// Nil for a file that is damaged, or not a board of this Wisp. Those are counted and left alone.
    private static func entry(in file: URL) -> ShelfEntry? {
        guard let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent) else { return nil }
        return (try? Data(contentsOf: file)).flatMap { try? ShelfEntry(json: $0, id: id) }
    }

    func write(_ entry: ShelfEntry) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try entry.json().write(to: file(of: entry.id), options: .atomic)
    }

    func delete(_ id: ShelfEntry.ID) throws { try remove(file(of: id)) }

    func deleteAll() throws { try all().forEach(remove) }

    private func remove(_ file: URL) throws {
        do { try FileManager.default.removeItem(at: file) } catch CocoaError.fileNoSuchFile { return }  // it is gone already
    }

    private func file(of id: ShelfEntry.ID) -> URL { folder.appending(path: "\(id.uuidString).\(Self.type)", directoryHint: .notDirectory) }

    private func all() throws -> [URL] {
        guard FileManager.default.fileExists(atPath: folder.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == Self.type }
    }
}
