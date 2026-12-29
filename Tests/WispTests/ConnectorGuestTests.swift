import Foundation
import WispCore
import XCTest
@testable import Wisp

/// Who else asks Claude beside the person's own talk, with the plan: a process for each, two at once, and the others wait.
@MainActor
final class ConnectorGuestTests: PlanTestCase {
    private var connector: Connector!

    private func open() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: folder.appending(path: "settings").path))
        connector = Connector(setup: try setup(), keyStore: KeyStore(read: { nil }, save: { _ in }, delete: {}), defaults: defaults)
        connector.choose(.plan)
        addTeardownBlock { @MainActor [connector] in await connector?.shutdown() }
    }

    private func question(_ words: String) -> ScreenQuestion { ScreenQuestion(prompt: words, images: [], history: [], model: .opus, system: "S") }

    private func ask(_ words: String, _ id: UUID, _ rank: Connector.GuestRank) async throws -> Outcome {
        await read(try await connector.ask(question(words), for: id, as: rank))
    }

    /// Asks something with a long answer. Returns once its first words are there.
    private func askSlowly(_ id: UUID, _ rank: Connector.GuestRank) async throws -> Task<Outcome, Never> {
        let count = try turns().count
        let stream = try await connector.ask(question("slow"), for: id, as: rank)
        let answer = Task { await read(stream) }
        try await eventually("it is asked") { try self.turns().count > count }
        return answer
    }

    func testTwoAreAnsweredAtOnceAndEachKeepsItsProcess() async throws {
        try open()
        let (guide, document) = (UUID(), UUID())
        let writing = try await askSlowly(document, .document)
        let first = try await ask("hello", guide, .guide), second = try await ask("hello", guide, .guide)
        XCTAssertEqual([first.text, second.text], ["Hello there.", "Hello there."])
        XCTAssertFalse(writing.isCancelled)
        let pids = try turns().map(\.pid)
        XCTAssertNotEqual(pids[0], pids[1])
        XCTAssertEqual(pids[1], pids[2])
        XCTAssertEqual(connector.guests.count, 2)
        writing.cancel()
        _ = await writing.value
    }

    func testAThirdWaitsAndTheGuideGoesBeforeTheDocument() async throws {
        try open()
        let answers = [try await askSlowly(UUID(), .document), try await askSlowly(UUID(), .visitor)]
        var order: [String] = []
        let document = Task { let end = try await ask("hello", UUID(), .document); order += ["document"]; return end }
        try await eventually("the document waits") { self.connector.waitingGuests.count == 1 }
        let guide = Task { let end = try await ask("hello", UUID(), .guide); order += ["guide"]; return end }
        try await eventually("the guide waits") { self.connector.waitingGuests.count == 2 }
        XCTAssertEqual(try turns().count, 2, "Nobody is cut off, and no third process starts")
        answers[1].cancel()
        let last = try await guide.value
        XCTAssertEqual(last.text, "Hello there.")
        answers[0].cancel()
        _ = try await document.value
        XCTAssertEqual(order, ["guide", "document"])
        XCTAssertLessThanOrEqual(connector.guests.count, Connector.mostGuests)
    }

    func testOneThatOnlyRemembersMakesRoomButNotTheGuideForADocument() async throws {
        try open()
        let guide = UUID()
        _ = try await ask("hello", guide, .guide)
        let writing = try await askSlowly(UUID(), .document)
        let next = Task { try await ask("hello", UUID(), .document) }
        try await eventually("it waits") { self.connector.waitingGuests.count == 1 }
        XCTAssertTrue(connector.guests.contains { $0.id == guide })
        writing.cancel()
        let end = try await next.value
        XCTAssertEqual(end.text, "Hello there.")
        // Whoever stands at the door comes before the document that is written by now.
        _ = try await ask("hello", UUID(), .visitor)
        XCTAssertEqual(connector.guests.map(\.rank), [.guide, .visitor])
    }

    func testWhoeverWaitsCanGiveUpOrBeSentAway() async throws {
        try open()
        let answers = [try await askSlowly(UUID(), .document), try await askSlowly(UUID(), .document)]
        let (one, other) = (UUID(), UUID())
        let waiting = [one, other].map { id in Task { try await ask("hello", id, .guide) } }
        try await eventually("both wait") { self.connector.waitingGuests.count == 2 }
        waiting[0].cancel()
        connector.endGuest(other)
        for task in waiting {
            do {
                _ = try await task.value
                XCTFail("Nobody has asked it")
            } catch { XCTAssertTrue(error is CancellationError, "\(error)") }
        }
        XCTAssertTrue(connector.waitingGuests.isEmpty)
        XCTAssertEqual(try turns().count, 2)
        connector.endGuests()
        for answer in answers { _ = await answer.value }
        XCTAssertTrue(connector.guests.isEmpty)
    }

    func testOnlyThoseOfOneKindAreEnded() async throws {
        try open()
        let guide = UUID()
        _ = try await ask("hello", guide, .guide)
        _ = try await ask("hello", UUID(), .visitor)
        connector.endGuests(.visitor)
        XCTAssertEqual(connector.guests.map(\.id), [guide])
    }

    func testAFailedQuestionLeavesRoom() async throws {
        try open()
        for _ in 0 ..< 3 {
            let end = try await ask("limit", UUID(), .document)
            XCTAssertNotNil(end.error)
        }
        try await eventually("nobody is busy any more") { self.connector.guests.allSatisfy { $0.question == nil } }
    }
}
