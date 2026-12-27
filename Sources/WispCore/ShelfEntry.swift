import Foundation

/// A board on the shelf: the draw lines that make it, and what is needed to find it again.
///
/// It holds nothing else of a conversation: no question, no answer, no picture of the screen and no marks.
public struct ShelfEntry: Equatable, Sendable, Identifiable {
    public let id: UUID
    /// As it is read, with math in letters. The draw lines have it as it was written.
    public let title: String
    /// "flow", "chart", "math" and so on.
    public let kind: String
    /// When it was drawn, or changed since.
    public let date: Date
    public let isPinned: Bool
    public let lines: [String]
    /// Lines of math that Claude sent for it and that could not be read, so that a copy can say what is missing.
    public let lostLines: Int
    /// The board whose text goes on on this one.
    public let continues: UUID?
    /// The title and all words on the board, ready to be searched.
    let index: ShelfIndex

    public init(
        id: UUID = UUID(), title: String, kind: String, date: Date, isPinned: Bool = false, lines: [String], lostLines: Int = 0,
        continues: UUID? = nil
    ) {
        self.id = id
        self.title = title
        self.kind = kind
        // As exact as the file has it, so that what is read back is equal.
        self.date = Date(timeIntervalSince1970: date.timeIntervalSince1970)
        self.isPinned = isPinned
        self.lines = lines
        self.lostLines = lostLines
        self.continues = continues
        index = ShelfIndex(title: title, lines: lines)
    }

    /// Whether every word of a search is on the board, without words such as "the" and "and" unless there are no others. An empty
    /// search finds everything.
    public func matches(_ search: String) -> Bool { index.holds(ShelfIndex.withoutFillers(ShelfIndex.words(in: search))) }

    /// The entries that have to go so that no more than `limit` are left: the oldest first, and pinned ones only when nothing
    /// else is left. The one that was just added is never among them.
    public static func excess(in entries: [ShelfEntry], over limit: Int, sparing newest: UUID) -> [UUID] {
        let oldestFirst = entries.filter { $0.id != newest }.sorted { $0.date < $1.date }
        let order = oldestFirst.filter { !$0.isPinned } + oldestFirst.filter(\.isPinned)
        return order.prefix(max(0, entries.count - limit)).map(\.id)
    }
}

// MARK: - Its file

public extension ShelfEntry {
    enum Unreadable: Error, Equatable { case version(Int), noBoard }

    private static let version = 1

    /// The version comes first, so that a later Wisp can change everything else.
    private struct File: Codable {
        let version: Int
        let title: String
        let kind: String
        let date: Date
        let isPinned: Bool
        let lines: [String]
        /// Only there when some were lost.
        let lostLines: Int?
        /// Only there for a text that has more than one board.
        let continues: UUID?
    }

    private struct Version: Decodable { let version: Int }

    func json() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .secondsSince1970
        return try encoder.encode(File(
            version: Self.version, title: title, kind: kind, date: date, isPinned: isPinned, lines: lines, lostLines: lostLines > 0 ? lostLines : nil,
            continues: continues
        ))
    }

    /// Throws for a file that is damaged, or that a later Wisp wrote.
    init(json: Data, id: UUID) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let version = try decoder.decode(Version.self, from: json).version
        guard version == Self.version else { throw Unreadable.version(version) }
        let file = try decoder.decode(File.self, from: json)
        guard file.lines.first?.hasPrefix("@board ") ?? false else { throw Unreadable.noBoard }
        self.init(
            id: id, title: file.title, kind: file.kind, date: file.date, isPinned: file.isPinned, lines: file.lines, lostLines: max(file.lostLines ?? 0, 0),
            continues: file.continues
        )
    }
}
