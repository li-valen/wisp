import WispHandsFakes
import XCTest
@testable import WispHandsCore

/// A wait at the end of a reply is over when the screen is quiet, and the next look is taken meanwhile.
@MainActor
final class ReplyEndingTests: XCTestCase {
    private func settles(_ reply: String, limits: HandsLimits = .standard) async throws -> [String] {
        let kit = LoopKit()
        _ = try await kit.loop(ScriptedBrain([reply, "That is all."], pieceLength: 500), limits: limits).run()
        return kit.log.all.filter { $0.hasPrefix("settle") }.map { String($0.dropFirst(7)) }
    }
    private let key = "\(SettleMoment.after(.key(KeyChord(.character("f"), .command))))"
    private let wait = "\(SettleMoment.after(.wait()))", endOfWait = "\(SettleMoment.endOfWait)", endOfTurn = "\(SettleMoment.endOfTurn)"

    func testTheLastWaitIsHowTheTurnSettles() async throws {
        let settled = try await settles("@do key cmd+f\n@do wait\n")
        XCTAssertEqual(settled, [key, endOfWait])
    }

    func testAWaitInTheMiddleIsAStep() async throws {
        let settled = try await settles("@do key cmd+f\n@do wait\n@do key cmd+f\n")
        XCTAssertEqual(settled, [key, wait, key, endOfTurn])
        let twice = try await settles("@do key cmd+f\n@do wait\n@do key cmd+f\n@do wait\n")
        XCTAssertEqual(twice, [key, wait, key, endOfWait])
    }

    /// Something else may come up while an app opens, and whoever has asked for a number of seconds gets them.
    func testWhatMayTakeLongIsWaitedForAsEver() async throws {
        let opened = try await settles("@do open \"Notes\"\n@do wait\n")
        XCTAssertEqual(opened.suffix(2), [wait, endOfTurn])
        let counted = try await settles("@do key cmd+f\n@do wait 0.01\n")
        XCTAssertEqual(counted.last, endOfTurn)
    }

    func testAStepThatCameToNothingIsNotWaitedFor() async throws {
        let settled = try await settles("@do click e99\n@do wait\n")
        XCTAssertFalse(settled.contains(endOfWait), "\(settled)")
    }

    func testNothingIsLostAtTheLimit() async throws {
        let limits = HandsLimits(stepsPerTurn: 2)
        let settled = try await settles("@do key cmd+f\n@do wait\n@do key cmd+f\n", limits: limits)
        XCTAssertEqual(settled, [key, wait, endOfTurn])
    }
}
