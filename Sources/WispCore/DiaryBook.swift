import Foundation

/// The last questions, and where the conversation begins that Claude still knows. Every change returns a new book.
public struct DiaryBook: Equatable, Sendable {
    public static let mostQuestions = 200
    /// For so long after its last question a conversation goes on when Wisp is started again.
    static let longestPause: TimeInterval = 24 * 60 * 60

    /// What Claude still has to be told about a task, see `TaskTrace.note`. It names the steps, so it goes with the question that they were for.
    public struct Note: Codable, Equatable, Sendable {
        public let text: String
        public let question: DiaryEntry.ID
    }

    /// The newest last.
    public let entries: [DiaryEntry]
    /// What was asked before this belongs to no conversation any more.
    let talkBegan: Date
    public let note: Note?

    public init() { self.init([], from: Date(timeIntervalSince1970: 0), note: nil) }

    private init(_ entries: [DiaryEntry], from talkBegan: Date, note: Note?) {
        self.entries = entries.suffix(Self.mostQuestions)
        self.talkBegan = Date(timeIntervalSince1970: talkBegan.timeIntervalSince1970)
        self.note = note.flatMap { note in entries.contains { $0.id == note.question } ? note : nil }
    }

    // MARK: - Keeping

    /// - Parameters:
    ///   - note: What Claude has to be told about its task.
    ///   - keepsNote: Whether what was to be told before still is, because nothing came of this question.
    public func adding(_ entry: DiaryEntry, note: String?, keepsNote: Bool = false) -> DiaryBook {
        let new = note.map { Note(text: $0, question: entry.id) }
        return DiaryBook(entries + [entry], from: talkBegan, note: new ?? (keepsNote ? self.note : nil))
    }

    /// More of the answer to the last question, told later. The same as `Conversation.continuing`.
    public func continuing(_ question: String, with words: String) -> DiaryBook {
        changingLast(question) { $0.answered([$0.answer, words].compactMap { $0 }.joined(separator: " ")) }
    }

    /// Without the last answer, which was taken back.
    public func withdrawing(_ question: String) -> DiaryBook { changingLast(question) { $0.answered(nil) } }

    private func changingLast(_ question: String, _ change: (DiaryEntry) -> DiaryEntry) -> DiaryBook {
        guard let last = entries.last, last.question == question else { return self }
        return DiaryBook(entries.dropLast() + [change(last)], from: talkBegan, note: note)
    }

    /// The last question drew this board.
    public func drawing(_ board: UUID) -> DiaryBook {
        guard let last = entries.last, last.date >= talkBegan, !last.boards.contains(board) else { return self }
        return DiaryBook(entries.dropLast() + [last.with(boards: last.boards + [board])], from: talkBegan, note: note)
    }

    /// This board stays whatever becomes of the conversation.
    public func releasing(_ board: UUID) -> DiaryBook {
        guard entries.contains(where: { $0.boards.contains(board) }) else { return self }
        return DiaryBook(entries.map { $0.with(boards: $0.boards.filter { $0 != board }) }, from: talkBegan, note: note)
    }

    public func removing(_ id: DiaryEntry.ID) -> DiaryBook { DiaryBook(entries.filter { $0.id != id }, from: talkBegan, note: note) }

    /// - Parameter note: The one that went with it, unless there is a newer one.
    public func restoring(_ entry: DiaryEntry, note: Note? = nil) -> DiaryBook {
        DiaryBook(Self.joined(entries, [entry]), from: talkBegan, note: self.note ?? note)
    }

    public func withoutNote() -> DiaryBook { DiaryBook(entries, from: talkBegan, note: nil) }

    /// Both lists as one. What is only in `newer` came later, and so did its note.
    public func merged(with newer: DiaryBook) -> DiaryBook {
        let isNewer = (newer.entries.last?.date ?? .distantPast) > (entries.last?.date ?? .distantPast)
        return DiaryBook(Self.joined(entries, newer.entries), from: max(talkBegan, newer.talkBegan), note: isNewer ? newer.note : note)
    }

    private static func joined(_ entries: [DiaryEntry], _ others: [DiaryEntry]) -> [DiaryEntry] {
        let known = Set(entries.map(\.id))
        return (entries + others.filter { !known.contains($0.id) }).sorted { $0.date < $1.date }
    }

    // MARK: - The conversation

    /// The questions behind the answers that `Conversation` has, with those in between that got none.
    public var talk: [DiaryEntry] {
        let talk = entries.filter { $0.date >= talkBegan }
        let answered = talk.indices.filter { talk[$0].answer != nil }
        guard answered.count > Conversation.limit else { return talk }
        return Array(talk[answered[answered.count - Conversation.limit]...])
    }

    /// The boards of the conversation, each with the number of answers before the one that drew on it last.
    public var boards: [UUID: Int] {
        talk.reduce(into: (boards: [UUID: Int](), answers: 0)) { found, entry in
            entry.boards.forEach { found.boards[$0] = found.answers }
            if entry.answer != nil { found.answers += 1 }
        }.boards
    }

    /// What is there now is only a list from here on.
    public func startingAnew(at now: Date) -> DiaryBook { DiaryBook(entries, from: now, note: nil) }

    public func forgettingTalk(at now: Date) -> DiaryBook {
        let forgotten = Set(talk.map(\.id))
        return DiaryBook(entries.filter { !forgotten.contains($0.id) }, from: now, note: nil)
    }

    /// After a restart: the same conversation if it is less than a day old.
    public func resumed(at now: Date) -> DiaryBook {
        guard let last = entries.last, now.timeIntervalSince(last.date) >= Self.longestPause else { return self }
        return startingAnew(at: now)
    }
}

// MARK: - Its file

public extension DiaryBook {
    enum Unreadable: Error, Equatable { case version(Int) }

    private static let version = 1

    /// The version comes first, so that a later Wisp can change everything else.
    private struct File: Codable {
        let version: Int
        let talkBegan: Date
        let note: Note?
        let questions: [DiaryEntry]
    }

    private struct Version: Decodable { let version: Int }

    func json() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .secondsSince1970
        return try encoder.encode(File(version: Self.version, talkBegan: talkBegan, note: note, questions: entries))
    }

    /// Throws for a file that is damaged, or that a later Wisp wrote.
    init(json: Data) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let version = try decoder.decode(Version.self, from: json).version
        guard version == Self.version else { throw Unreadable.version(version) }
        let file = try decoder.decode(File.self, from: json)
        self.init(file.questions, from: file.talkBegan, note: file.note)
    }
}
