import WispDoor
import WispHandsCore
import XCTest
@testable import Wisp

/// A Wisp with all of its parts, and Claude Code at its door. What `DoorAppCase` is for the door alone.
@MainActor
class DoorTogetherCase: TogetherTestCase {
    static let terminal = WispHandsCore.FrontApp(name: "Terminal", bundleID: "com.apple.Terminal")
    /// Short, because macOS takes no long path for a socket.
    private let address = DoorAddress(folder: FileManager.default.temporaryDirectory.appending(path: "door-\(UUID().uuidString.prefix(8))"))
    private lazy var client = DoorClient(at: address)
    private let sender = DoorSender(name: "claude-code", host: "com.mitchellh.ghostty")

    override func tearDown() async throws {
        if FileManager.default.fileExists(atPath: address.folder.path) { try FileManager.default.removeItem(at: address.folder) }
        try await super.tearDown()
    }

    func open(_ hands: NotedHands = NotedHands(), hearing words: String? = nil, session: URLSession? = nil) async throws -> AppState {
        door = Door(at: address)
        let app = try await wisp(hands, hearing: words, session: session)
        app.door.turn(on: true)
        XCTAssertNil(app.door.problem)
        return app
    }

    func call(_ wish: DoorWish) async -> DoorAnswer {
        await withCheckedContinuation { waiter in client.call(wish, by: sender, patience: 15) { waiter.resume(returning: $0) } }
    }

    /// Returns once nothing of it is left.
    @discardableResult
    func guest(_ app: AppState, _ words: String, line: UInt = #line) async throws -> DoorAnswer {
        let answer = await call(.ask(words))
        try await eventually("the guest has gone (line \(line))") { app.door.guest == nil }
        return answer
    }

    /// Asks for something that takes long, and returns once it is on its way.
    func begin(_ wish: DoorWish) -> Task<DoorAnswer, Never> { Task { await call(wish) } }

    static func typed(_ text: String) -> String { "\(HandCommand.type(text: text, into: nil))" }
    static func pressed(_ keys: String) -> String { "\(HandCommand.key(KeyChord(parsing: keys)!))" }
}
