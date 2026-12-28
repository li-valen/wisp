import HeadStartCore
import XCTest
@testable import Wisp

/// The head start brings an app forward while the keys are still down.
@MainActor
final class NamedAppTests: EarlyTestCase {
    /// A task has opened it behind a moment ago, and would send it back there.
    func testAnAppThatTheyNameMayStayInFront() async throws {
        let apps = TwoApps()
        hands = apps
        (mac.apps, mac.front) = ([AppName(name: "Notes", isRunning: true)], "Mail")
        let app = try app("open Notes")
        var stays: Int?
        mac.opensAt = { _ in stays = apps.stays }
        app.beginListening()
        try await eventually("it has come forward") { self.mac.opened == ["Notes"] }
        XCTAssertEqual(stays, 1)
        app.finishListening()
        try await eventually("it is over") { app.phase == .idle && app.commandAtWork == nil }
        await app.shutdown()
    }
}
