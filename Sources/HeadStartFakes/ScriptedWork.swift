import CoreGraphics
import HeadStartCore

/// Stands in for the Mac and for Claude, and notes when it was asked to do what. Nothing leaves the process.
@MainActor
public final class ScriptedWork: HeadStartWork {
    public struct Look: Equatable, Sendable {
        public let number: Int
        /// When it was begun, which is what it shows.
        public let takenAt: Moment
        /// What was in the windows then.
        public let content: String
        /// What else would go with a question then, such as an open board.
        public let attached: String
    }

    public struct Request: Equatable, Sendable {
        public let words: String
        public let look: Int
        public let attached: String
    }

    /// What Claude writes, and when. The times count from the request.
    public struct Reply: Sendable {
        public let pieces: [Piece]
        public let failure: (any Error & Sendable)?

        public struct Piece: Sendable {
            public let at: Moment
            public let text: String

            public init(at: Moment, text: String) {
                self.at = at
                self.text = text
            }
        }

        public init(pieces: [Piece], failure: (any Error & Sendable)? = nil) {
            self.pieces = pieces
            self.failure = failure
        }

        /// Writes the text at a steady pace, in pieces of a few characters.
        public init(
            _ text: String, firstText: Duration = .milliseconds(760), charactersPerSecond: Double = 320, pieceLength: Int = 4
        ) {
            let characters = Array(text)
            let pieces = stride(from: 0, to: characters.count, by: pieceLength).map { start in
                Piece(
                    at: firstText + .seconds(Double(start) / charactersPerSecond),
                    text: String(characters[start..<min(start + pieceLength, characters.count)])
                )
            }
            self.init(pieces: pieces)
        }

        /// Breaks off with this error after so much time, before any text.
        public static func failing(_ error: any Error & Sendable, after time: Duration) -> Reply {
            Reply(pieces: [Piece(at: time, text: "")], failure: error)
        }
    }

    public enum Entry: Equatable, Sendable {
        case connect
        case look(Int)
        case asked(String, look: Int)
        case cancelled(String)
        /// It is of no use any more, and nothing of it may be left.
        case tookBack(String)
        case finished(String)
        case opened(String)
        /// The answer is about this look.
        case adopted(Int)
    }

    public struct NotAllowed: Error, Equatable { public init() {} }

    public var canGuess = true
    public var tellsSettled = false
    public var apps: [AppName] {
        get {
            onApps()
            return installed
        }
        set { installed = newValue }
    }
    /// Called whenever somebody looks up the apps.
    public var onApps: () -> Void = {}
    private var installed: [AppName] = []
    public var screen = ScreenMark(front: "1/1", displays: [CGRect(x: 0, y: 0, width: 1600, height: 1000)], pointer: .zero, inputs: 0)
    /// Changes by itself, without a trace in `screen`.
    public var content = "a page"
    /// Goes with every question, and changes without a trace in `screen` and in the pictures.
    public var attached = ""
    /// What may be done early for some words.
    public var leaves: (String) -> EarlyLeave = { _ in .all }
    public var keyPresses: UInt32 = 0
    /// What an error of `reply` stands for.
    public var meaning = AskFailure.connection
    public var lookTime: Duration = .milliseconds(150)
    public var openTime: Duration = .milliseconds(200)
    /// How long a question takes to be put together, as while the list of controls is still being read.
    public var requestTime: Duration = .zero
    public var lookFailure: (any Error & Sendable)?
    public var openFailure: (any Error & Sendable)?
    public var inputTokens = 4000
    /// Whether the API says how many tokens it counted.
    public var tellsTokens = true
    public private(set) var log: [(at: Moment, entry: Entry)] = []
    private let clock: VirtualClock
    private let reply: @MainActor (String) -> Reply
    private var looks = 0

    public init(clock: VirtualClock, reply: @escaping @MainActor (String) -> Reply = { Reply("You said: \($0).\n") }) {
        self.clock = clock
        self.reply = reply
    }

    public var entries: [Entry] { log.map(\.entry) }
    public var asked: [String] {
        entries.compactMap { if case let .asked(words, _) = $0 { return words } else { return nil } }
    }

    public func moment(of entry: Entry) -> Moment? { log.first { $0.entry == entry }?.at }
    public func moment(where isWanted: (Entry) -> Bool) -> Moment? { log.first { isWanted($0.entry) }?.at }

    public func mark() -> ScreenMark { screen }
    public func openConnection() { note(.connect) }
    public func leave(for words: String) -> EarlyLeave { leaves(words) }
    public func takeBack(_ request: Request) { note(.tookBack(request.words)) }

    public func look() async throws -> Look {
        looks += 1
        let look = Look(number: looks, takenAt: clock.now, content: content, attached: attached)
        note(.look(look.number))
        try await clock.sleep(until: clock.now + lookTime)
        if let lookFailure { throw lookFailure }
        return look
    }

    public func showsSame(_ earlier: Look, _ later: Look) async -> Bool { earlier.content == later.content }
    public func adopt(_ look: Look) async { note(.adopted(look.number)) }
    public func meaning(of error: any Error) -> AskFailure { meaning }

    public func request(for words: String, with look: Look, asOf now: Look) async throws -> Request {
        if requestTime > .zero { try await clock.sleep(until: clock.now + requestTime) }
        return Request(words: words, look: look.number, attached: now.attached)
    }

    public func ask(_ request: Request, hear: @escaping @MainActor (ReplyNews) -> Void) async throws {
        let words = request.words
        note(.asked(words, look: request.look))
        let (start, reply) = (clock.now, reply(words))
        do {
            for piece in reply.pieces {
                try await clock.sleep(until: start + piece.at)
                if tellsTokens, !piece.text.isEmpty, piece.at == reply.pieces.first?.at {
                    hear(.tokens(TokenCount(input: inputTokens, output: 1)))
                }
                if !piece.text.isEmpty { hear(.text(piece.text)) }
            }
        } catch {
            note(.cancelled(words))
            throw error
        }
        if let failure = reply.failure { throw failure }
        note(.finished(words))
    }

    public func estimatedTokens(for request: Request) -> Int { inputTokens }

    public func bringForward(_ app: AppName) async throws {
        try await clock.sleep(until: clock.now + openTime)
        if let openFailure { throw openFailure }
        note(.opened(app.name))
        screen = ScreenMark(
            front: app.name, displays: screen.displays, pointer: screen.pointer, inputs: screen.inputs
        )
    }

    private func note(_ entry: Entry) { log += [(clock.now, entry)] }
}
