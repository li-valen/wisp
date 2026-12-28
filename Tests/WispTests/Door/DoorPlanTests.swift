import WispCore
import WispDoor
import WispHandsCore
import XCTest
@testable import Wisp

/// With the Claude plan a process remembers all that it was asked, pictures included. So nobody at the door shares one with the person.
@MainActor
final class DoorPlanTests: DoorAppCase {
    private func planApp() async throws -> AppState {
        try Data(#"{"loggedIn": true, "authMethod": "claude.ai"}"#.utf8).write(to: config.appending(path: "auth.json"))
        let app = try openApp(cues: NotedCues())
        app.connector.choose(.plan)
        app.connector.checkPlan()
        await app.connector.finishPlanCheck()
        XCTAssertEqual(app.connection.plan, .ready)
        return app
    }

    private func words(_ turn: Launch) -> String { (turn.entry["turn"] as? [Any] ?? []).compactMap { $0 as? String }.joined(separator: "\n") }

    func testAVisitorHasAProcessOfTheirOwn() async throws {
        let app = try await planApp()
        try setMode("say", to: "The rank is 3.")
        try await ask(app, "What is the rank of this matrix?")
        try setMode("say", to: "Two owls.")
        for question in ["What is on the screen?", "Are you sure?"] {
            let end = await call(.ask(question))
            XCTAssertEqual(end.text, "Two owls.")
            try await over(app)
        }
        try setMode("say", to: "Because of the third row.")
        try await ask(app, "Why three?")
        let pids = try turns().map(\.pid), (person, visitor) = (pids[0], pids[1])
        XCTAssertEqual(pids, [person, visitor, visitor, person])
        XCTAssertNotEqual(person, visitor)
        XCTAssertFalse(words(try turns()[1]).contains("rank"), "Nobody can ask it what the person has asked")
        XCTAssertFalse(words(try turns()[3]).contains("owls"), "And the person's does not carry theirs along")

        let other = await call(.ask("What did they ask you before?"), by: DoorClient(at: address))
        XCTAssertFalse(other.hasFailed, other.text)
        let last = try XCTUnwrap(try turns().last)
        XCTAssertFalse([person, visitor].contains(last.pid))
        XCTAssertFalse(words(last).contains("owls") || words(last).contains("rank"))
        try await eventually("one at a time") { !self.isAlive(visitor) }
        try await over(app)

        // The first one comes back, and the new process gets their talk as text.
        _ = await call(.ask("How many owls?"))
        XCTAssertTrue(words(try XCTUnwrap(try turns().last)).contains("Two owls."))
        try await over(app)
        let guest = try XCTUnwrap(try turns().last).pid
        app.clearHistory()
        try await eventually("Forget conversation is for all of them") { !self.isAlive(guest) }
        await app.shutdown()
    }

    func testClosingTheDoorEndsTheProcess() async throws {
        let app = try await planApp()
        try setMode("say", to: "Two owls.")
        _ = await call(.ask("What is on the screen?"))
        let guest = try XCTUnwrap(try turns().last).pid
        try await over(app)
        XCTAssertTrue(isAlive(guest), "It is ready for the next one")
        app.door.turn(on: false)
        try await eventually("nothing stays behind") { !self.isAlive(guest) }
        await app.shutdown()
    }
}
