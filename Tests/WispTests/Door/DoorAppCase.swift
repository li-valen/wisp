import WispCore
import WispDoor
import WispHandsCore
import XCTest
@testable import Wisp

/// Wisp with its door open in a folder of the test, and somebody who comes in. Nothing is really clicked, and nothing is heard.
@MainActor
class DoorAppCase: HandsTestCase {
    /// Short, because macOS takes no long path for a socket.
    let address = DoorAddress(folder: FileManager.default.temporaryDirectory.appending(path: "door-\(UUID().uuidString.prefix(8))"))
    let sender = DoorSender(name: "claude-code", host: "com.mitchellh.ghostty")
    private(set) lazy var client = DoorClient(at: address)
    static let terminal = WispHandsCore.FrontApp(name: "Ghostty", bundleID: "com.mitchellh.ghostty", window: "claude")

    override func tearDown() async throws {
        if FileManager.default.fileExists(atPath: address.folder.path) { try FileManager.default.removeItem(at: address.folder) }
        try await super.tearDown()
    }

    func openApp(_ hands: NotedHands = NotedHands(), sight: DoorSight = DoorSight(), cues: (any CuePlaying)? = nil) throws -> AppState {
        door = Door(at: address, sight: sight)
        let app = try app(hands, cues: cues)
        app.door.turn(on: true)
        XCTAssertNil(app.door.problem)
        return app
    }

    func call(_ wish: DoorWish, patience: Double? = 15, by client: DoorClient? = nil) async -> DoorAnswer {
        let (client, sender) = (client ?? self.client, sender)
        return await withCheckedContinuation { waiter in client.call(wish, by: sender, patience: patience) { waiter.resume(returning: $0) } }
    }

    /// Everything of it is over, also what is still being looked at.
    func over(_ app: AppState) async throws {
        try await finish(app)
        try await eventually("the guest has gone") { app.door.guest == nil }
    }

    /// Asks for something that takes long, and returns once it is on its way.
    func begin(_ wish: DoorWish, by client: DoorClient? = nil) -> Task<DoorAnswer, Never> { Task { await call(wish, by: client) } }
}

extension DoorAnswer {
    var pictures: Int { parts.count { if case .jpeg = $0 { true } else { false } } }
}
