import Foundation
import WispCore
import WispHandsCore

/// Keeps the last questions, if the person wants that: in memory to be found at once, and in one file.
///
/// The file is read and written off the main thread, and only after an answer. With the switch off there is no file. Without a folder
/// nothing is ever written, which is what tests get unless they name one.
@MainActor
final class Diary: ObservableObject {
    /// In the user's defaults. No case of `Switch`: those stand in the panel, and this one belongs behind More.
    static let switchKey = "keepQuestions"
    static let standardFolder = URL.applicationSupportDirectory.appending(path: "Wisp/questions", directoryHint: .isDirectory)

    @Published private(set) var isOn = false
    @Published private(set) var book = DiaryBook()
    /// What was deleted one by one, the last one at the end. All of it can still be put back.
    @Published private(set) var deleted: [DiaryEntry] = []
    /// What Forget conversation took away last, for as long as it can be put back.
    @Published private(set) var forgotten: [DiaryEntry] = []
    /// Files that are damaged or from a later Wisp. They are left alone.
    @Published private(set) var unreadable = 0
    /// Why something could not be written or deleted, or nil when all is well.
    @Published private(set) var problem: String?
    private(set) var isLoaded = false

    /// Opens the window with the questions.
    var onShow: (() -> Void)?

    /// The question whose answer is on its way, with what was drawn for it.
    private struct Page {
        let question: String
        let date: Date
        var boards: [UUID] = []

        func with(boards: [UUID]) -> Page { Page(question: question, date: date, boards: boards) }
        func with(_ words: String) -> Page { Page(question: question + "\n" + words, date: date, boards: boards) }
    }

    private let files: DiaryFiles?
    private var file: URL?
    private var defaults = UserDefaults.standard
    @Published private var page: Page?
    /// What was typed since the conversation began. Only here, so that a later answer that repeats it can be told from others.
    private var typed = TypedText()
    /// The last of it, which is only looked at when an answer is over.
    private var newlyTyped: [String] = []
    /// Goes with the one of `deleted` that it is about.
    private var deletedNote: DiaryBook.Note?
    /// The note was forgotten before the file was read.
    private var isNoteForgotten = false
    private var readingSince = Date.now
    /// Goes on with the conversation of the book. False if there is a newer one.
    private var recall: (DiaryBook) -> Bool = { _ in false }

    init(folder: URL? = nil) { files = folder.map(DiaryFiles.init) }

    /// - Parameter recall: Gets what was kept before Wisp was started, unless something was asked since.
    func connect(to defaults: UserDefaults, recall: @escaping (DiaryBook) -> Bool) {
        (self.defaults, self.recall) = (defaults, recall)
        if defaults.bool(forKey: Self.switchKey) { turnOn() }
    }

    // MARK: - The switch

    /// Whether turning it off would delete nothing. Until the file was read, nobody knows.
    var hasNothing: Bool { isLoaded && book.entries.isEmpty && unreadable == 0 }

    func turnOn() {
        guard !isOn else { return }
        (isOn, problem, readingSince, isNoteForgotten) = (true, nil, .now, false)
        defaults.set(true, forKey: Self.switchKey)
        read()
    }

    /// Deletes what is there. If that fails the switch goes back on, because the questions are still kept.
    func turnOff() {
        (isOn, isLoaded, book, unreadable) = (false, false, DiaryBook(), 0)
        letGo()
        defaults.set(false, forKey: Self.switchKey)
        files?.run({ try $0.deleteAll() }) { [weak self] result in
            guard case let .failure(error) = result, let self else { return }
            turnOn()
            problem = "Your questions could not be deleted. \(error.localizedDescription)"
        }
    }

    private func read() {
        guard let files else { return isLoaded = true }
        files.run({ try $0.load() }) { [weak self] in self?.finishReading($0) }
    }

    private func finishReading(_ result: Result<DiaryFiles.Contents, Error>) {
        guard isOn, !isLoaded else { return }
        switch result {
        case let .success(found):
            (isLoaded, file, unreadable) = (true, found.file, found.unreadable)
            let (resumed, asked) = (found.book.resumed(at: .now), book)
            let older = isNoteForgotten ? resumed.withoutNote() : resumed
            // Whatever was asked or forgotten while the file was read began a conversation of its own.
            let isUntouched = asked == DiaryBook() && page == nil
            book = isUntouched && recall(older) ? older : older.startingAnew(at: readingSince).merged(with: asked)
            if !isUntouched || isNoteForgotten { write() }
        case let .failure(error):
            problem = "Wisp could not read your questions. \(error.localizedDescription)"
        }
    }

    // MARK: - Keeping

    /// Whether the end of an answer has still to be written down. Ask before anything is put together for that.
    var isWaiting: Bool { page != nil }

    /// A question goes out to Claude. One with a password in it goes into no file, and neither does its answer.
    func begin(_ question: String) {
        guard isOn else { return }
        (page, deletedNote) = (Secrets.isOne(question) ? nil : Page(question: question, date: .now), nil)
    }

    /// What was typed is remembered, to take it out of this answer and of those that come after it.
    func note(_ news: HandsNews) {
        if isOn, case let .began(command, _) = news, let text = command.writes { newlyTyped += [text] }
    }

    /// They have said this in the middle of the answer, which goes on.
    func goesOn(with words: String) { page = page.flatMap { Secrets.isOne(words) ? nil : $0.with(words) } }

    private func readTyped() -> TypedText {
        (typed, newlyTyped) = (newlyTyped.reduce(typed) { $0.adding($1) }, [])
        return typed
    }

    /// A board goes with the conversation from now on, or it stays whatever becomes of that. The last lines of an answer that was cut off are
    /// drawn after its end was written down.
    func note(board: UUID, belongs: Bool) {
        guard isOn else { return }
        if let page {
            let others = page.boards.filter { $0 != board }
            self.page = page.with(boards: belongs ? others + [board] : others)
            if belongs { return }
        }
        change { belongs ? $0.drawing(board) : $0.releasing(board) }
    }

    /// The answer is over. Does nothing if that was said already.
    /// - Parameters:
    ///   - note: What Claude has to be told about the task.
    ///   - keepsNote: Whether it still has to be told what there was to tell before.
    func end(answer: String?, steps: [DiaryEntry.Step], ending: DiaryEntry.Ending, note: String?, keepsNote: Bool = false) {
        guard let page else { return }
        self.page = nil
        let typed = readTyped()
        if let answer, Secrets.isShown(in: answer) { return }  // as with a password in the question
        let entry = DiaryEntry(date: page.date, question: page.question, answer: answer, steps: steps, ending: ending, boards: page.boards, typed: typed)
        change { $0.adding(entry, note: note.map(typed.hiddenInNames), keepsNote: keepsNote) }
    }

    /// More of the answer to the last question was told.
    func goOn(_ question: String, with words: String) { change { $0.continuing(question, with: readTyped().hidden(in: words)) } }
    /// The last answer was taken back.
    func withdraw(_ question: String) { change { $0.withdrawing(question) } }

    // MARK: - Forgetting

    /// How many questions `forgetConversation` would delete now, with the one whose answer is on its way.
    var forgettable: Int { isOn ? book.talk.count + (page == nil ? 0 : 1) : 0 }

    /// Deletes the questions of the conversation: those that Claude still has.
    func forgetConversation() {
        letGo()
        forgotten = book.talk
        change { $0.forgettingTalk(at: .now) }
    }

    /// Another company answers from now on, and hears nothing of what was asked before. The questions stay in the list.
    func startAnew() { change { $0.startingAnew(at: .now) } }

    /// Puts them back into the list, where they belong to no conversation any more.
    func undoForgetting() {
        let entries = forgotten
        forgotten = []
        change { entries.reduce($0) { $0.restoring($1) } }
    }

    func endUndoForgetting() {
        if !forgotten.isEmpty { forgotten = [] }
    }

    /// Claude does not hear of the last task any more. Its question stays in the list.
    func forgetNote() {
        (deletedNote, isNoteForgotten) = (nil, isOn && !isLoaded)
        change { $0.withoutNote() }
    }

    /// Deletes one question. It can be put back until the window closes.
    func delete(_ id: DiaryEntry.ID) {
        guard let entry = book.entries.first(where: { $0.id == id }) else { return }
        deleted += [entry]
        if let note = book.note, note.question == id { deletedNote = note }
        change { $0.removing(id) }
    }

    /// Puts back what was deleted last. What was deleted before that is next.
    func undoDeleting() {
        guard let last = deleted.last else { return }
        deleted = deleted.dropLast()
        change { [deletedNote] in $0.restoring(last, note: deletedNote) }
    }

    /// Lets go of what was deleted. After this it is gone from memory, too.
    func endUndo() {
        deletedNote = nil
        if !deleted.isEmpty { deleted = [] }
    }

    func removeAll() {
        (book, unreadable, deleted, deletedNote, forgotten) = (DiaryBook(), 0, [], nil, [])
        save("deleted") { try $0.deleteAll() }
    }

    /// Everything that is only in memory.
    private func letGo() {
        (page, typed, newlyTyped) = (nil, TypedText(), [])
        (deleted, deletedNote, forgotten) = ([], nil, [])
    }

    // MARK: - The file

    private func change(_ change: (DiaryBook) -> DiaryBook) {
        guard isOn else { return }
        let next = change(book)
        guard next != book else { return }
        book = next
        write()
    }

    private func write() {
        // Until it was read, nobody knows what is in it.
        guard isLoaded, let file else { return }
        save("kept") { [book] in try book.entries.isEmpty ? $0.delete(file) : $0.write(book, to: file) }
    }

    private func save(_ what: String, _ work: @escaping @Sendable (DiaryFiles) throws -> Void) {
        files?.run(work) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success: if problem != nil { problem = nil }
            case let .failure(error): problem = "Your questions could not be \(what). \(error.localizedDescription)"
            }
        }
    }

    /// Returns when everything is written. Call it before quitting.
    func settle() async { await files?.settle() }
}
