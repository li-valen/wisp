import CoreGraphics
import WispHandsFakes
import XCTest
@testable import WispHandsCore

/// A task that comes to nothing although every step works.
@MainActor
final class SameAgainTests: XCTestCase {
    private let kit = LoopKit()

    /// Pictures that go on changing, as while a page scrolls.
    private struct Moving: PictureTaking {
        let log: CallLog
        func pictures(of screen: Int?) -> [HandsPicture] {
            log.add("picture")
            return [HandsPicture(jpeg: Data([UInt8(log.all.count % 250)]), label: "Screen", screen: FakePictures.screen)]
        }
    }

    private func run(_ replies: [String], pictures: (any PictureTaking)? = nil) async throws -> (outcome: HandsOutcome, messages: [String]) {
        let brain = ScriptedBrain(replies)
        let outcome = try await kit.loop(brain, pictures: pictures).run("Scroll down until you find it", pictures: LoopKit.onePicture)
        return (outcome, await brain.turns.map(HandsPrompt.message))
    }

    /// Thirty looks and five minutes went by, each of them paid for.
    func testTheSameThatChangesNothingEndsTheTask() async throws {
        let (outcome, messages) = try await run(Array(repeating: "@do scroll down 5\n", count: 30))
        XCTAssertEqual(outcome, .gaveUp(.circles))
        XCTAssertEqual(kit.performed.count, 3)
        XCTAssertFalse(messages[1].contains("same as before"))
        XCTAssertTrue(messages[2].hasPrefix("Steps: all done. They were the same as before, and again nothing has changed."), messages[2])
    }

    func testAnotherWayIsFine() async throws {
        let (outcome, messages) = try await run(["@do scroll down 5\n", "@do scroll down 5\n", "@do key end\n", "@do key end\n", "@do scroll down 5\n", "It is not there."])
        XCTAssertEqual(outcome, .answered)
        XCTAssertEqual(messages.filter { $0.contains("same as before") }.count, 2)
    }

    /// The page moves, or something loads.
    func testWhatChangesSomethingMayBeDoneAsOftenAsItTakes() async throws {
        let (outcome, _) = try await run(Array(repeating: "@do scroll down 5\n", count: 8) + ["There it is."], pictures: Moving(log: CallLog()))
        XCTAssertEqual(outcome, .answered)
        let waits = try await run(Array(repeating: "@do wait 0.01\n", count: 8) + ["It is loaded."])
        XCTAssertEqual(waits.outcome, .answered)
    }
}
