import CoreGraphics
import WispCore
import XCTest
@testable import WispHandsCore

/// Where looking things up, whole ways in one reply and reflexes meet in one task.
@MainActor
final class JoinedTaskTests: XCTestCase {
    private let kit = LoopKit()
    private let game = FrontApp(name: "Chrome", bundleID: "com.google.Chrome", window: "Game", frame: CGRect(x: 0, y: 0, width: 800, height: 600), pid: 5, windowNumber: 9)
    private let line = "@do reflex 60 \"Playing\" order()\n"

    /// Counts how often it was asked to play.
    private final class Runner: ReflexRunning, @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        var runs: Int { lock.withLock { count } }
        func getReady(for look: ScreenLook) {}
        func run(_ order: ReflexOrder, at place: ReflexPlace, _ way: ReflexWay) async -> ReflexReport {
            lock.withLock { count += 1 }
            try? await Task.sleep(for: .milliseconds(50))  // Claude has long ended its reply by then
            return ReflexReport(end: .quiet, clicks: 9, seconds: 1)
        }
    }

    /// A page with one field, which never says that it holds anything.
    private struct Field: ElementListing {
        let list: ElementList
        /// Called when Wisp looks whether the field holds what was typed.
        var looks: @Sendable () async -> Void = {}
        func begin() {}
        func read() -> ElementList { list }
        func aim(_ command: HandCommand, on screens: [ScreenFrame]) -> Aim { Aim(context: ActionContext(app: list.app, kind: .field, name: "Name")) }
        func preview(isNew: Bool) async throws -> ElementList {
            await looks()
            return list
        }
    }

    private struct Settling: ScreenSettling {
        let settles: @Sendable (SettleMoment) async throws -> Void
        func begin() {}
        func settle(_ moment: SettleMoment) async throws { try await settles(moment) }
        func end() {}
    }

    private var list: ElementList {
        ElementList(app: game, elements: [ScreenElement(id: ElementID(1), kind: .field, name: "Name", frame: CGRect(x: 100, y: 100, width: 80, height: 30))])
    }

    private func loop(
        _ brain: any HandsBrain, _ runner: Runner = Runner(), listing: (any ElementListing)? = nil, asks: Bool = true, settles: (@Sendable (SettleMoment) async throws -> Void)? = nil
    ) -> HandsLoop {
        var settings = HandsSettings(askBeforeRisky: asks)
        settings.mayReflex = true
        return HandsLoop(
            brain: brain, pictures: FakePictures(log: kit.log), listing: listing ?? Field(list: list), hands: FakeHands(log: kit.log),
            settling: settles.map { Settling(settles: $0) } ?? InstantSettling(log: kit.log), watcher: kit.watcher, stage: kit.stage, poster: kit.poster, reflexes: runner, settings: settings, mark: .plain
        )
    }

    // MARK: - Reflexes

    /// The program may have sent it or gone on to another page, so an empty field is no sign of anything.
    func testAReflexMayEmptyWhatWasTypedBefore() async throws {
        let brain = ScriptedBrain(["@do type e1 \"Nora\"\n" + line + "@do done \"Played.\"", "never asked"]), runner = Runner()
        let outcome = try await loop(brain, runner).run("Type my name and play this", pictures: LoopKit.onePicture)
        XCTAssertEqual(outcome, .done("Played."))
        XCTAssertEqual(runner.runs, 1)
    }

    func testAReflexRunsInATaskThatBeganWithAPage() async throws {
        let given = PageNote(text: "Address: https://games.example/\n\nReaction test. Click when it turns green.", remarks: [])
        for (words, asks) in [("Go to games.example, open the reaction test and play it for me", true), ("Play the reaction test on this page", true)] {
            let runner = Runner(), brain = ScriptedBrain(["Off we go.\n" + line, "Done."])
            _ = try await loop(brain, runner, asks: asks).run(words, pictures: LoopKit.onePicture, page: PageStart(words, given: given))
            XCTAssertEqual(runner.runs, 1, words)
        }
        let opened = Runner(), brain = ScriptedBrain(["Let me see.\n@do open \"https://games.example/\"\n", "Off we go.\n" + line, "Done."])
        _ = try await loop(brain, opened).run("Open the reaction test and play it", pictures: LoopKit.onePicture, page: PageStart("Open the reaction test and play it"))
        XCTAssertEqual(opened.runs, 1)
    }

    /// The second try is a new beginning, with everything that the first one had.
    func testAnExcuseKeepsTheWordsAboutReflexes() async throws {
        let brain = ScriptedBrain(["I can't see that here.", "Off we go.\n" + line, "Forty."]), runner = Runner(), question = "How far can you get in this game?"
        _ = try await loop(brain, runner).run(question, pictures: LoopKit.onePicture, page: PageStart(question))
        let turns = await brain.turns, message = HandsPrompt.message(for: turns[1])
        XCTAssertTrue(message.hasPrefix(HandsPrompt.secondTry))
        XCTAssertTrue(message.contains(ReflexPrompt.text()))
        XCTAssertEqual(runner.runs, 1)
        XCTAssertFalse(kit.stage.heard.contains("can't"))
    }

    // MARK: - Escape

    func testEscapeWhileClaudeIsAskedOnceMore() async throws {
        let brain = StreamingBrain(log: kit.log) { turn, write in
            write(turn.isSecondTry ? "From here, " : "I can't see that here.")
            if turn.isSecondTry { try await Task.sleep(for: .seconds(20)) }
        }
        let loop = loop(brain), work = Task { try await loop.run("How far is it", pictures: LoopKit.onePicture, page: PageStart("How far is it")) }
        await waitUntil("it was asked again") { brain.turns.count == 2 }
        loop.stop(.escape)
        let outcome = try await work.value
        XCTAssertEqual(outcome, .stopped(.escape))
        XCTAssertEqual(brain.turns.count, 2)
        XCTAssertFalse(kit.stage.heard.contains("can't"))
    }

    /// The last wait of a reply is no step any more, but how the turn settles.
    func testEscapeWhileALastWaitGoesOn() async throws {
        let watcher = kit.watcher, brain = ScriptedBrain(["@do click e1\n@do wait\n", "never asked"])
        let outcome = try await loop(brain) { moment in
            guard case .endOfWait = moment else { return }
            await watcher.onStop?(.escape)
            try await Task.sleep(for: .seconds(20))
        }.run("Press it", pictures: LoopKit.onePicture)
        XCTAssertEqual(outcome, .stopped(.escape))
        let turns = await brain.turns
        XCTAssertEqual(turns.count, 1)
    }

    func testEscapeWhileTheFieldsAreLookedAt() async throws {
        let watcher = kit.watcher, brain = ScriptedBrain(["@do type e1 \"Nora\"\n@do done \"All filled in.\"", "never asked"])
        let listing = Field(list: list) { await watcher.onStop?(.escape) }
        let outcome = try await loop(brain, listing: listing).run("Type my name", pictures: LoopKit.onePicture)
        XCTAssertEqual(outcome, .stopped(.escape))
        XCTAssertFalse(kit.stage.heard.contains("All filled in."))
    }
}
