import CoreGraphics
import WispHandsFakes
import XCTest
@testable import WispHandsCore

/// The hands with a head start: looks for questions that may never be asked, and looks that are taken while the screen still settles.
@MainActor
final class HeadStartHandsTests: XCTestCase {
    private let tree = FakeTree()
    private let kit = LoopKit()
    private let screens = [FakeTree.screen]

    private func click(_ number: Int) -> HandCommand { .click(.element(ElementID(number))) }

    private func row(_ name: String, _ index: Int, in window: TreeNode) -> TreeNode {
        tree.add("AXButton", name, at: CGRect(x: 10, y: 40 + 30 * Double(index), width: 200, height: 20), in: window)
    }

    private func assertGone(_ number: Int, _ reader: ElementReader<TreeDesktop>, line: UInt = #line) async {
        await assertThrows(HandsFailure.gone, line: line) { try await reader.aim(self.click(number), on: self.screens) }
    }

    // MARK: What the numbers mean

    /// A mail arrives, and the list uses the element of Monday's mail for Tuesday's.
    func testALookThatClaudeHasNotSeenDoesNotChangeWhatANumberMeans() async throws {
        let window = tree.window()
        let mail = row("Monday", 0, in: window)
        let reader = ElementReader(desktop: TreeDesktop(window: window))
        await reader.adopt(try await reader.preview(isNew: true))
        tree.change(mail) { $0.title = "Tuesday" }
        let later = try await reader.preview(isNew: false)
        await assertGone(1, reader)
        await reader.adopt(later)
        let aim = try await reader.aim(click(1), on: screens)
        XCTAssertEqual(aim.label, "Tuesday", "now Claude has seen it")
    }

    /// The person talks again while the numbers of the last answer still count.
    func testTheLookOfTheNextQuestionLeavesTheNumbersOfThisOneAlone() async throws {
        let window = tree.window()
        _ = row("Monday", 1, in: window)
        let reader = ElementReader(desktop: TreeDesktop(window: window))
        await reader.adopt(try await reader.preview(isNew: true))
        _ = row("Sunday", 0, in: window)
        let next = try await reader.preview(isNew: true)
        XCTAssertEqual(next.elements.map(\.name), ["Sunday", "Monday"])
        let aim = try await reader.aim(click(1), on: screens)
        XCTAssertEqual(aim.label, "Monday")
        await assertGone(2, reader)
    }

    func testANewQuestionStartsAtOneAndAStrangeListChangesNothing() async throws {
        let window = tree.window()
        _ = row("Monday", 0, in: window)
        _ = row("Tuesday", 1, in: window)
        let reader = ElementReader(desktop: TreeDesktop(window: window))
        _ = try await reader.read()
        let list = try await reader.preview(isNew: true)
        XCTAssertEqual(list.elements.map(\.id), [ElementID(1), ElementID(2)])
        await reader.adopt(ElementList(app: nil, elements: []))
        let aim = try await reader.aim(click(2), on: screens)
        XCTAssertEqual(aim.label, "Tuesday", "a list that this reader did not make changes nothing")
    }

    func testACancelledLookDoesNotAskTheApp() async throws {
        let window = tree.window()
        let reader = ElementReader(desktop: TreeDesktop(window: window))
        let calls = tree.calls
        let looking = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await reader.preview(isNew: true)
        }
        let result = await looking.result
        XCTAssertThrowsError(try result.get()) { XCTAssertTrue($0 is CancellationError) }
        XCTAssertEqual(tree.calls, calls)
    }

    // MARK: A question that was asked early

    /// The list of a guess is the one that its answer was written for, whatever was read since.
    func testTheAnswerActsOnTheListThatIsUsedAndNotOnTheNewest() async throws {
        let window = tree.window()
        let first = row("Monday", 0, in: window)
        let reader = ElementReader(desktop: TreeDesktop(window: window))
        let brain = ScriptedBrain(["@do click e1\n@do done \"Opened.\"\n", "It has changed."])
        let loop = kit.loop(brain, listing: reader)
        let early = loop.peek()
        await early.isRead(within: .seconds(5))
        tree.change(first) { $0.title = "Tuesday" }
        await loop.lookAhead().isRead(within: .seconds(5))
        loop.use(early)
        _ = try await loop.run()
        let turns = await brain.turns
        XCTAssertEqual(turns.first?.look.list.elements.map(\.name), ["Monday"])
        XCTAssertEqual(kit.performed, [], "Tuesday must not be clicked for Monday")
    }

    /// What is asked early is put together in the same way as what is asked in the end.
    func testTheFirstTurnCanBePutTogetherWithoutAskingAnyone() async throws {
        let window = tree.window()
        _ = row("New", 0, in: window)
        let reader = ElementReader(desktop: TreeDesktop(window: window))
        let brain = ScriptedBrain(["The blue one."])
        let loop = kit.loop(brain, listing: reader)
        let list = loop.lookAhead()
        await list.isRead(within: .seconds(5))
        let ahead = HandsPrompt.message(for: HandsLoop.firstTurn("Which one?", pictures: LoopKit.onePicture, list: list))
        var turns = await brain.turns
        XCTAssertEqual(turns.count, 0)
        _ = try await loop.run("Which one?")
        turns = await brain.turns
        XCTAssertEqual(turns.map(HandsPrompt.message), [ahead])
        XCTAssertTrue(ahead.contains("e1 button \"New\""), ahead)
        XCTAssertEqual(HandsPrompt.message(for: HandsLoop.firstTurn("Which one?", pictures: LoopKit.onePicture, list: nil)), "Which one?")
    }

    /// The numbers of the task before would otherwise still count.
    func testAListThatIsLateLeavesNoNumbers() async throws {
        let window = tree.window()
        _ = row("Monday", 0, in: window)
        let reader = ElementReader(desktop: TreeDesktop(window: window))
        _ = try await reader.read()
        let loop = kit.loop(ScriptedBrain(["@do click e1\n", "It went away."]), listing: reader)
        loop.use(EarlyList {
            try await Task.sleep(for: .milliseconds(300))
            return ElementList(app: nil, elements: [])
        })
        _ = try await loop.run()
        XCTAssertEqual(kit.performed, [])
    }

    func testWaitingForAListEnds() async throws {
        let list = EarlyList {
            try await Task.sleep(for: .seconds(2))
            return ElementList(app: nil, elements: [])
        }
        let time = await ContinuousClock().measure { await list.isRead(within: .milliseconds(40)) }
        XCTAssertLessThan(time, .milliseconds(1000))
        XCTAssertNil(list.list)
    }

    // MARK: Between the turns

    func testTheNextLookBeginsWhileTheScreenSettles() async throws {
        for (reply, looksAhead) in [("@do click e1\n", true), ("@do click e1\n@do wait\n", true), ("@do click e1\n", false), ("@do click e1\n@do wait\n", false)] {
            let kit = LoopKit()
            let window = tree.window()
            _ = row("New", 0, in: window)
            let listing = CountingReader(ElementReader(desktop: TreeDesktop(window: window)), log: kit.log)
            let brain = ScriptedBrain([reply, "That is all."], pieceLength: 500)
            let loop = HandsLoop(
                brain: brain, pictures: FakePictures(log: kit.log), listing: listing, hands: FakeHands(log: kit.log),
                settling: SlowSettling(log: kit.log), watcher: kit.watcher, stage: kit.stage, poster: kit.poster,
                settings: .looking(ahead: looksAhead), mark: .plain
            )
            _ = try await loop.run()
            let order = kit.log.all.filter { ["preview", "quiet", "adopt"].contains($0) }
            XCTAssertEqual(order, looksAhead ? ["preview", "quiet", "adopt"] : ["quiet", "preview", "adopt"], reply)
            let turns = await brain.turns
            XCTAssertTrue(turns[1].results.allSatisfy { $0.status == .ok }, "The wait counts as done")
        }
    }

    /// Reading a window can take as long as writing a step, and the step would wait behind it.
    func testNoLookStandsInTheWayOfTheNextStep() async throws {
        let window = tree.window()
        let rows = ["Monday", "Tuesday", "Wednesday"].enumerated().map { row($0.element, $0.offset, in: window) }
        let (tree, log) = (tree, kit.log)
        let hands = ScriptedHands(log: log) { _, _, _ in
            for (row, name) in zip(rows, ["Tuesday", "Wednesday", "Thursday"]) { tree.change(row) { $0.title = name } }
        }
        let listing = CountingReader(ElementReader(desktop: TreeDesktop(window: window)), log: log)
        let brain = StreamingBrain(log: log) { turn, write in
            guard turn.number == 1 else { return write("I stopped there.") }
            write("@do click e1\n")
            try await Task.sleep(for: .milliseconds(200))
            log.add("next step")
            write("@do click e2\n")
        }
        let loop = kit.loop(brain, listing: listing, hands: hands, settings: .looking(ahead: true))
        _ = try await loop.run()
        XCTAssertEqual(log.all.first { ["preview", "next step"].contains($0) }, "next step")
        XCTAssertEqual(kit.performed.count, 1, "Wednesday must not be clicked for Tuesday")
        XCTAssertEqual(brain.turns.last?.look.list.elements.map(\.name), ["Tuesday", "Wednesday", "Thursday"])
    }
}

private extension HandsSettings {
    static func looking(ahead looksAhead: Bool) -> HandsSettings {
        var settings = HandsSettings()
        settings.looksAhead = looksAhead
        return settings
    }
}

/// The real reader, noting what it is asked.
private struct CountingReader: ElementListing {
    private let reader: ElementReader<TreeDesktop>
    private let log: CallLog

    init(_ reader: ElementReader<TreeDesktop>, log: CallLog) {
        self.reader = reader
        self.log = log
    }

    func begin() async { await reader.begin() }
    func read() async throws -> ElementList { try await reader.read() }

    func preview(isNew: Bool) async throws -> ElementList {
        log.add("preview")
        return try await reader.preview(isNew: isNew)
    }

    func adopt(_ list: ElementList) async {
        log.add("adopt")
        await reader.adopt(list)
    }

    func aim(_ command: HandCommand, on screens: [ScreenFrame]) async throws -> Aim {
        try await reader.aim(command, on: screens)
    }

    func inFront() async -> FrontApp? { await reader.inFront() }
    func judges(_ asksBeforeRisky: Bool) async { await reader.judges(asksBeforeRisky) }
}

/// An app that reports each step at once and is quiet a while after it.
private actor SlowSettling: ScreenSettling {
    private let log: CallLog
    private var last: ContinuousClock.Instant?

    init(log: CallLog) { self.log = log }

    func begin() {}
    func end() {}
    func lastChange() -> ContinuousClock.Instant? { last }

    func settle(_ moment: SettleMoment) async throws {
        guard [.endOfTurn, .endOfWait].contains(moment) else { return last = .now }
        try await Task.sleep(for: .milliseconds(120))
        log.add("quiet")
    }
}
