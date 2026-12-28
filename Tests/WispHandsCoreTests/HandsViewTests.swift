import CoreGraphics
import WispHandsFakes
import XCTest
@testable import WispHandsCore

/// Keys, menus, text without a target and pixels go to whatever is in front, so that has to be what Claude saw.
@MainActor
final class HandsViewTests: XCTestCase {
    private let notes = FrontApp(name: "Notes", bundleID: "com.apple.Notes", frame: CGRect(x: 0, y: 0, width: 800, height: 600))
    private let pages = FrontApp(name: "Pages", bundleID: "com.apple.iWork.Pages", frame: CGRect(x: 0, y: 0, width: 800, height: 600))

    /// A listing whose list says one app, while another may be in front by the time of a step.
    private final class SwitchingListing: ElementListing, @unchecked Sendable {
        private let lock = NSLock()
        private var front: FrontApp
        private let listed: FrontApp

        init(listed: FrontApp, front: FrontApp) {
            self.listed = listed
            self.front = front
        }

        func bring(_ app: FrontApp) { lock.withLock { front = app } }
        func begin() {}
        func read() -> ElementList { ElementList(app: listed, elements: []) }
        func inFront() -> FrontApp? { lock.withLock { front } }

        func aim(_ command: HandCommand, on screens: [ScreenFrame]) -> Aim {
            Aim(point: CGPoint(x: 5, y: 5), end: CGPoint(x: 9, y: 9), context: ActionContext(app: lock.withLock { front }))
        }
    }

    private func results(_ steps: String, _ listing: SwitchingListing, hands: (any HandsActing)? = nil) async throws
        -> (performed: Int, statuses: [StepResult.Status]) {
        let kit = LoopKit()
        let brain = ScriptedBrain([steps, "I see."])
        let hands = hands ?? FakeHands(log: kit.log)
        _ = try await kit.loop(brain, listing: listing, hands: hands).run()
        let turns = await brain.turns
        return (kit.performed.count, turns.last?.results.map(\.status) ?? [])
    }

    func testNothingGoesToAnAppThatClaudeDidNotSee() async throws {
        let steps = ["type \"Milk\"", "key cmd+w", "menu \"Edit > Delete\"", "scroll down", "click 5 5", "drag e1 5 5", "type 5 5 \"x\""]
        for step in steps {
            let switched = try await results("@do \(step)\n", SwitchingListing(listed: notes, front: pages))
            XCTAssertEqual(switched.statuses, [.failed(.gone)], step)
            XCTAssertEqual(switched.performed, 0, step)
            let same = try await results("@do \(step)\n", SwitchingListing(listed: notes, front: notes))
            XCTAssertEqual(same.statuses, [.ok], step)
        }
    }

    func testElementsAndAppsAreFoundWhateverIsInFront() async throws {
        for step in ["click e1", "type e1 \"Milk\"", "scroll e1 down", "open \"Notes\"", "focus \"Notes\""] {
            let switched = try await results("@do \(step)\n", SwitchingListing(listed: notes, front: pages))
            XCTAssertEqual(switched.statuses, [.ok], step)
        }
    }

    func testAPixelNeedsTheWindowWhereItWas() async throws {
        let moved = FrontApp(name: "Notes", bundleID: "com.apple.Notes", window: "New", frame: CGRect(x: 40, y: 0, width: 800, height: 600))
        let click = try await results("@do click 5 5\n", SwitchingListing(listed: notes, front: moved))
        XCTAssertEqual(click.statuses, [.failed(.gone)])
        let key = try await results("@do key cmd+s\n", SwitchingListing(listed: notes, front: moved))
        XCTAssertEqual(key.statuses, [.ok], "for a key only the app counts")
        let renamed = FrontApp(name: "Notes", bundleID: "com.apple.Notes", window: "New", frame: notes.frame)
        let title = try await results("@do click 5 5\n", SwitchingListing(listed: notes, front: renamed))
        XCTAssertEqual(title.statuses, [.ok], "titles change all the time")
    }

    /// What a step of the reply has brought to the front is where the next one belongs.
    func testStepsMayMoveOnToAnotherApp() async throws {
        let listing = SwitchingListing(listed: notes, front: notes)
        let hands = ScriptedHands(log: CallLog()) { [pages] command, _, _ in
            if case .open = command { listing.bring(pages) }
        }
        let steps = "@do open \"Pages\"\n@do key cmd+n\n@do type \"Milk\"\n"
        let moved = try await results(steps, listing, hands: hands)
        XCTAssertEqual(moved.statuses, [.ok, .ok, .ok])
    }

    /// Typing and scrolling bring nothing up, so what comes up then was not Wisp.
    func testAnAppThatComesUpWhileWispTypesIsNotItsOwnDoing() async throws {
        for step in ["type \"Milk\"", "scroll down"] {
            let listing = SwitchingListing(listed: notes, front: notes)
            let hands = ScriptedHands(log: CallLog()) { [pages] _, _, _ in listing.bring(pages) }
            let result = try await results("@do \(step)\n@do key cmd+w\n", listing, hands: hands)
            XCTAssertEqual(result.statuses, [.ok, .failed(.gone)], step)
        }
    }

    // MARK: - Things that are not there yet

    func testNothingActsOnWhatWasThereBeforeAPageHasOpened() async throws {
        let kit = LoopKit()
        let hands = ScriptedHands(log: kit.log, effect: { if case .open = $0 { return .notInSight(nil) } else { return .done } }) { _, _, _ in }
        let brain = ScriptedBrain(["@do open \"https://example.com\"\n@do key tab\n@do type \"Ann\"\n", "There it is."])
        let outcome = try await kit.loop(brain, hands: hands).run()
        XCTAssertEqual(outcome, .answered)
        XCTAssertEqual(kit.performed.count, 1)
        let turns = await brain.turns
        XCTAssertEqual(turns.last?.results.map(\.status).prefix(2), [.ok, .notRun])
    }

    func testDoneAndOtherAppsNeedNotWaitForIt() async throws {
        let kit = LoopKit()
        let hands = ScriptedHands(log: kit.log, effect: { _ in .notInSight(nil) }) { _, _, _ in }
        let brain = ScriptedBrain(["@do open \"Dash\"\n@do open \"Notes\"\n@do done \"Both are open.\"\n"])
        let outcome = try await kit.loop(brain, hands: hands).run()
        XCTAssertEqual(outcome, .done("Both are open."))
        XCTAssertEqual(kit.performed.count, 2)
    }

    // MARK: - After a yes

    func testANewWindowTitleDoesNotTakeAYesBack() async throws {
        let kit = LoopKit()
        let listing = ScriptedListing { _, earlier in
            let app = FrontApp(name: "Safari", bundleID: "com.apple.Safari", window: "Inbox (\(earlier))")
            return Aim(point: CGPoint(x: 5, y: 5), context: ActionContext(app: app, kind: .button, name: "Send"))
        }
        let outcome = try await kit.loop(ScriptedBrain(["@do click e1\n@do done \"Sent.\""]), listing: listing).run()
        XCTAssertEqual(outcome, .done("Sent."))
        XCTAssertEqual(kit.stage.questions.count, 1)
        XCTAssertEqual(kit.performed.count, 1)
    }

    func testAThingUnderAPixelThatTurnsIntoAnotherOneIsNotClicked() async throws {
        func statuses(_ first: ActionContext, _ second: ActionContext) async throws -> [StepResult.Status] {
            let kit = LoopKit()
            let brain = ScriptedBrain(["@do click 5 5\n", "I see."])
            let listing = ScriptedListing { _, earlier in Aim(point: .zero, context: earlier == 0 ? first : second) }
            _ = try await kit.loop(brain, listing: listing).run()
            return await brain.turns.last?.results.map(\.status) ?? []
        }
        let next = ActionContext(kind: .button, name: "Next")
        let changed = try await statuses(next, ActionContext(kind: .button, name: "Reject"))
        XCTAssertEqual(changed, [.failed(.gone)])
        let other = try await statuses(next, ActionContext(kind: .link, name: "Next"))
        XCTAssertEqual(other, [.failed(.gone)])
        let ticking = try await statuses(ActionContext(name: "0:31"), ActionContext(name: "0:32"))
        XCTAssertEqual(ticking, [.ok], "a clock runs on")
    }
}
