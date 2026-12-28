import XCTest
@testable import WispDoor

/// Each test has a door of its own in a folder of its own. The path has to be short, see `DoorProblem.tooLongPath`.
class DoorTestCase: XCTestCase {
    let address = DoorAddress(folder: FileManager.default.temporaryDirectory.appending(path: "door-\(UUID().uuidString.prefix(8))"))
    let sender = DoorSender(name: "claude-code", host: "com.apple.Terminal")

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: address.folder.path) { try FileManager.default.removeItem(at: address.folder) }
    }

    /// Notes what comes, from any thread.
    final class Noted<Thing: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var things: [Thing] = []
        var all: [Thing] { lock.withLock { things } }
        func add(_ thing: Thing) { lock.withLock { things += [thing] } }
    }

    func eventually(_ what: String, within seconds: Double = 5, _ isSo: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
        let end = Date.now + seconds
        while !isSo() {
            guard Date.now < end else { return XCTFail("Not in time: \(what)", file: file, line: line) }
            try await Task.sleep(for: .milliseconds(2))
        }
    }

    /// Answers each call with the same words, or as it is told.
    func listener(
        news: Noted<String> = Noted(),
        _ answer: @escaping @Sendable (DoorCall, DoorGuest) -> Void = { $1.answer(DoorAnswer(call: $0.id, parts: [.text("Yes.")])) },
        isFriend: @escaping @Sendable (uid_t) -> Bool = { $0 == geteuid() }
    ) throws -> DoorListener {
        try DoorListener(at: address, isFriend: isFriend) { event in
            switch event {
            case let .call(call, guest):
                news.add("\(call.wish)")
                answer(call, guest)
            case .left: news.add("left")
            }
        }
    }
}

extension DoorClient {
    func call(_ wish: DoorWish, by sender: DoorSender, patience: Double? = nil) async -> DoorAnswer {
        await withCheckedContinuation { waiter in call(wish, by: sender, patience: patience) { waiter.resume(returning: $0) } }
    }
}
