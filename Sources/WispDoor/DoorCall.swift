import Foundation

/// What Claude Code can ask of Wisp. Goes through the door as one line of JSON, see `DoorChannel`.
public enum DoorWish: Codable, Equatable, Sendable {
    case look
    /// A task or a question in plain words, as if the person had said it.
    case ask(String)
    case status
    /// Lines as in HANDS.md, section 1, without the mark in front of them.
    case steps([String])
    case stop
    /// Nobody waits any more for the answer to the call with this number.
    case letGo(Int)
}

/// Who knocks.
public struct DoorSender: Codable, Equatable, Sendable {
    /// The app it runs in, as macOS tells the programs that an app starts.
    public static let hostKey = "__CFBundleIdentifier"
    private static let longestName = 24
    private static let known = ["claude-code": "Claude Code", "codex-mcp-client": "Codex", "cursor-vscode": "Cursor"]
    private static let signs = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -."))

    /// What the person and Claude read. A program says by itself what it is called, so only plain signs are left of it.
    public let name: String
    /// The bundle id of the app that it runs in, such as a terminal. Nil when nobody knows.
    public let host: String?

    public init(name: String, host: String? = ProcessInfo.processInfo.environment[hostKey]) {
        let plain = String(String.UnicodeScalarView((Self.known[name] ?? name).unicodeScalars.filter(Self.signs.contains)))
        let short = plain.prefix(Self.longestName).trimmingCharacters(in: .whitespaces)
        self.name = short.isEmpty ? "Another program" : short
        self.host = host
    }

    /// The same on this side: whoever speaks to the file without this code can have written anything.
    public init(from decoder: any Decoder) throws {
        let all = try decoder.container(keyedBy: CodingKeys.self)
        self.init(name: try all.decode(String.self, forKey: .name), host: try all.decodeIfPresent(String.self, forKey: .host))
    }
}

public struct DoorCall: Codable, Equatable, Sendable {
    private static let longestWait: Double = 600

    /// Counts for one connection. The answer has the same.
    public let id: Int
    public let wish: DoorWish
    public let sender: DoorSender
    /// How many seconds to wait for the end of a task before saying that it still goes on. Nil waits for as long as it takes.
    public let patience: Double?

    public init(id: Int, wish: DoorWish, sender: DoorSender, patience: Double? = nil) {
        (self.id, self.wish, self.sender, self.patience) = (id, wish, sender, patience)
    }

    /// The same as a time. Another program has written the number, and it can be any.
    public var wait: Duration? { patience.map { .seconds($0.isFinite ? min(max($0, 0), Self.longestWait) : 0) } }
}

public enum DoorPart: Codable, Equatable, Sendable {
    case text(String)
    case jpeg(Data)
}

public struct DoorAnswer: Codable, Equatable, Sendable {
    public let call: Int
    public let parts: [DoorPart]
    /// Whether what was asked for did not happen. The text says why.
    public let hasFailed: Bool

    public init(call: Int, parts: [DoorPart], hasFailed: Bool = false) {
        (self.call, self.parts, self.hasFailed) = (call, parts, hasFailed)
    }

    /// Its words, without the pictures.
    public var text: String { texts.joined(separator: "\n") }
    var firstText: String { texts.first ?? "" }
    private var texts: [String] { parts.compactMap { if case let .text(text) = $0 { text } else { nil } } }
}

/// Why nobody could be asked. Whoever reads it is mostly Claude Code, which can tell the person.
public enum DoorProblem: LocalizedError, Equatable {
    case closed, lost, stranger
    /// Another Wisp has it open.
    case taken
    case tooLongPath
    case system(String)

    public var errorDescription: String? {
        switch self {
        case .closed: "Wisp doesn't answer. Open Wisp, and turn on “\(Self.switchName)” in its panel, under More and then Claude Code."
        case .lost: "Wisp was closed, or “\(Self.switchName)” was turned off. Nobody knows how far it got, so look before you do it again."
        case .stranger: "What answers there does not belong to this user."
        case .taken: "Another Wisp is open that lets Claude Code in."
        case .tooLongPath: "The path of Wisp's folder is too long for macOS."
        case let .system(reason): reason
        }
    }

    /// Here, because the program that Claude Code starts knows nothing of the panel.
    public static let switchName = "Let Claude Code use Wisp"
}
