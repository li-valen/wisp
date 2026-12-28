import WispCore
import WispDoor
import WispHandsCore
import XCTest
@testable import Wisp

/// What the door itself costs, without Claude, real screens and real apps. The numbers are printed.
@MainActor
final class DoorSpeedTests: DoorAppCase {
    private func median(of count: Int, _ work: () async throws -> Void) async rethrows -> Duration {
        var times: [Duration] = []
        for _ in 0 ..< count {
            let start = ContinuousClock.now
            try await work()
            times += [start.duration(to: .now)]
        }
        return times.sorted()[count / 2]
    }

    func testAnAnswerIsThereAtOnce() async throws {
        let app = try openApp()
        let status = await median(of: 50) { _ = await call(.status) }
        let look = await median(of: 20) { _ = await call(.look) }
        let step = await median(of: 20) { _ = await call(.steps(["key cmd+n"])) }
        print("The door, measured: status \(status), look \(look), one step and a look \(step)")
        XCTAssertLessThan(status, .milliseconds(40))
        XCTAssertLessThan(step, .milliseconds(400))
        await app.shutdown()
    }

    /// The person's own questions: one more line that is not there, whether the door is open or not.
    func testTheirOwnQuestionsAreTheSameWithTheDoorOpen() async throws {
        let app = try openApp()
        let open = app.prompt(for: "What is this?", board: nil), system = app.system
        let time = await median(of: 200) { _ = app.prompt(for: "What is this?", board: nil) }
        app.door.turn(on: false)
        XCTAssertEqual(app.prompt(for: "What is this?", board: nil), open)
        XCTAssertEqual(app.system, system)
        print("The door, measured: writing a question takes \(time) with it open")
        await app.shutdown()
    }
}
