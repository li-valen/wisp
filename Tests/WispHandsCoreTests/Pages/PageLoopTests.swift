import CoreGraphics
import XCTest
@testable import WispHandsCore

/// Reading in the middle of an answer: the reply ends, the next one has the page, and on the Mac nothing at all has happened.
@MainActor
final class PageLoopTests: XCTestCase {
    /// Notes what it was asked, and has one text for everything.
    final class FakePages: PageReading, @unchecked Sendable {
        private let lock = NSLock()
        private var notes: [String] = []
        var asked: [String] { lock.withLock { notes } }
        var note = PageNote(text: "You have 30 days.", remarks: [])
        /// The names of apps that show none.
        var withoutPage: [String] = []
        private var permissions: [Bool] = []
        var mayAsk: [Bool] { lock.withLock { permissions } }

        func read(_ wish: PageWish, of owner: PageOwner, at place: CGPoint?, mayAsk: Bool) -> PageNote {
            lock.withLock {
                notes.append("\(wish) of \(owner)" + (place.map { " at \(Int($0.x)),\(Int($0.y))" } ?? ""))
                permissions.append(mayAsk)
            }
            if case let .app(app) = owner, withoutPage.contains(app.name) { return .noPage }
            return note
        }
    }

    private let kit = LoopKit()
    private let pages = FakePages()
    private let safari = FrontApp(name: "Safari", bundleID: "com.apple.Safari", window: "Help")

    private func loop(_ brain: any HandsBrain, _ settings: HandsSettings = HandsSettings(), limits: HandsLimits = .standard) -> HandsLoop {
        let button = ScreenElement(id: ElementID(1), kind: .button, name: "Buy", frame: CGRect(x: 100, y: 200, width: 40, height: 20))
        let loop = kit.loop(brain, listing: FakeListing(log: kit.log, list: ElementList(app: safari, elements: [button])), settings: settings, limits: limits)
        loop.pages = pages
        return loop
    }

    // MARK: - Reading is not acting

    func testThePageComesWithTheNextTurnAndNothingElseHappens() async throws {
        let brain = ScriptedBrain(["Let me read it.\n@do read page\n", "You have 30 days."])
        let outcome = try await loop(brain).run("How long can I return it?")
        XCTAssertEqual(outcome, .answered)
        XCTAssertEqual(kit.stage.heard, "Let me read it.\n|You have 30 days.|")
        XCTAssertEqual(kit.log.all, ["begin listing", "read"], "nothing was settled, pictured, watched or done")
        XCTAssertNil(kit.watcher.onStop)
        let turns = await brain.turns
        XCTAssertEqual(turns.count, 2)
        XCTAssertEqual(turns[1].look.pictures.count, 1, "a connection that remembers nothing still needs the picture")
        XCTAssertEqual(turns[1].look.list, turns[0].look.list, "so the numbers mean the same")
        XCTAssertTrue(turns[1].hasOnlyRead)
        XCTAssertTrue(HandsPrompt.message(for: turns[1]).contains("<page-1>\nYou have 30 days.\n</page-1>"))
        XCTAssertEqual(pages.asked, ["text of \(PageOwner.app(safari))"])
    }

    func testAnOrdinaryAnswerReadsNothing() async throws {
        _ = try await loop(ScriptedBrain(["It is blue."])).run()
        XCTAssertEqual(pages.asked, [])
    }

    func testAnElementAndAPixelAreReadWhereTheyAre() async throws {
        let brain = ScriptedBrain(["@do read html e1\n", "@do read html 800 500", "@do read html e9", "@do read html \"Buy\"", "Done."])
        _ = try await loop(brain).run()
        XCTAssertEqual(pages.asked.map { $0.components(separatedBy: " at ").dropFirst().joined() }, ["120,210", "800,500", ""])
        let turns = await brain.turns
        XCTAssertTrue(HandsPrompt.message(for: turns[3]).contains("not in the list"), "e9 was never there")
    }

    /// Proofs, LaTeX and hints must not act. They may well have to read.
    func testAnAnswerThatMustNotActMayRead() async throws {
        let brain = ScriptedBrain(["@do click e1\n@do read page\n", "Here."])
        _ = try await loop(brain).run("Check my proof", pictures: LoopKit.onePicture, canAct: false)
        XCTAssertEqual(kit.performed, [])
        XCTAssertEqual(pages.asked, ["text of front"], "it has no list that names the app")
    }

    // MARK: - Together with steps

    func testAStepBeforeItIsDoneFirstAndThePageIsTheOneAfterIt() async throws {
        let brain = ScriptedBrain(["@do click e1\n@do read page\n", "Bought."])
        _ = try await loop(brain).run()
        XCTAssertEqual(kit.performed.count, 1)
        let turns = await brain.turns
        XCTAssertFalse(turns[1].hasOnlyRead)
        XCTAssertTrue(kit.log.all.contains("pictures 1"), "the screen has changed")
        let message = HandsPrompt.message(for: turns[1])
        XCTAssertTrue(message.hasPrefix("Steps: all done.\n\n"), message)
        XCTAssertTrue(message.contains("<page-1>"))
    }

    func testAfterAFailedStepNothingIsRead() async throws {
        let brain = ScriptedBrain(["@do nonsense\n@do read page\n", "Oh."])
        _ = try await loop(brain).run()
        XCTAssertEqual(pages.asked, [])
    }

    /// Claude is told to end the reply there. What it makes up about a page that it has not seen is not heard.
    func testWhatFollowsItIsNotHeardAndNotDone() async throws {
        let brain = ScriptedBrain(["Moment.\n@do read page\nIt says 90 days.\n@do click e1\n", "It says 30 days."])
        _ = try await loop(brain).run()
        XCTAssertEqual(kit.stage.heard, "Moment.\n|It says 30 days.|")
        XCTAssertEqual(kit.performed, [])
    }

    /// Cutting a reply off costs the plan's process a second. One that ends by itself is read to its end.
    func testAReplyThatEndsThereIsNotCutOff() async throws {
        let brain = StreamingBrain(log: kit.log) { turn, write in
            guard turn.number == 1 else { return write("Yes.") }
            write("@do read page\n")
            try await Task.sleep(for: .milliseconds(30))
            write("\n")
        }
        _ = try await loop(brain).run()
        XCTAssertFalse(kit.log.all.contains("reply cut"))
        XCTAssertEqual(brain.turns.count, 2)
    }

    func testWhatWasReadStaysKnownInTheTurnsAfter() async throws {
        let brain = ScriptedBrain(["@do read page\n", "@do click e1\n", "Done."])
        _ = try await loop(brain).run()
        let turns = await brain.turns
        XCTAssertTrue(turns[2].earlier.contains { $0.message.contains("You have 30 days.") })
    }

    func testAStopEndsItWhileItReads() async throws {
        let loop = loop(ScriptedBrain(["@do read page\n", "Never asked for."]))
        let slow = SlowPages()
        loop.pages = slow
        let running = Task { try await loop.run() }
        await waitUntil("it reads") { slow.isReading }
        loop.stop(.escape)
        let outcome = try await running.value
        XCTAssertEqual(outcome, .stopped(.escape))
    }

    final class SlowPages: PageReading, @unchecked Sendable {
        private let lock = NSLock()
        private var hasBegun = false
        var isReading: Bool { lock.withLock { hasBegun } }
        func read(_ wish: PageWish, of owner: PageOwner, at place: CGPoint?, mayAsk: Bool) async -> PageNote {
            lock.withLock { hasBegun = true }
            do { try await Task.sleep(for: .seconds(20)) } catch {}  // ends when it is cancelled
            return .noPage
        }
    }

    func testItDoesNotGoOnReadingForever() async throws {
        let brain = ScriptedBrain(Array(repeating: "@do read page\n", count: 12) + ["Enough."])
        _ = try await loop(brain).run()
        XCTAssertEqual(pages.asked.count, TaskReading.most)
        let turns = await brain.turns
        XCTAssertTrue(HandsPrompt.message(for: try XCTUnwrap(turns.last)).contains("Answer with what you have"))
    }

    // MARK: - Whose page it is

    /// "Open Notes and write a summary of this page": Notes has none, and the page that was meant lies behind it.
    func testThePageBehindTheAppInFrontIsFound() async throws {
        let notes = FrontApp(name: "Notes", bundleID: "com.apple.Notes", window: "Notes")
        pages.withoutPage = ["Notes"]
        let brain = ScriptedBrain(["@do read page\n", "@do read html e1\n", "You have 30 days."])
        let button = ScreenElement(id: ElementID(1), kind: .button, name: "New", frame: CGRect(x: 100, y: 200, width: 40, height: 20))
        let loop = kit.loop(brain, listing: FakeListing(log: kit.log, list: ElementList(app: notes, elements: [button])))
        loop.pages = pages
        let start = PageStart("Open Notes and write a summary of this page") { [safari] in [.app(safari), .app(notes)] }
        _ = try await loop.run(start.words, pictures: LoopKit.onePicture, page: start)
        XCTAssertEqual(pages.asked, ["text of \(PageOwner.app(notes))", "text of \(PageOwner.app(safari))", "\(PageWish.element(.element(ElementID(1)))) of \(PageOwner.app(notes)) at 120,210"])
        let turns = await brain.turns, message = HandsPrompt.message(for: turns[1])
        XCTAssertTrue(message.contains("You have 30 days.") && message.contains("not in the app in front now"), message)
        XCTAssertTrue(HandsPrompt.message(for: turns[2]).contains("no web page"), "a place can only be in what is in front")
    }

    /// The browser had the page before a step brought Notes to the front. Its title is the one of the last look at it.
    func testThePageOfAnEarlierLookIsFoundAsItWasSeenLast() async throws {
        let refunds = FrontApp(name: "Safari", bundleID: "com.apple.Safari", window: "Refunds"), notes = FrontApp(name: "Notes", bundleID: "com.apple.Notes")
        pages.withoutPage = ["Notes"]
        let reading = TaskReading(pages, PageStart("Do it") { [safari] in [.app(safari)] })
        for app in [safari, refunds] { reading.saw(ScreenLook(pictures: [], screens: [], list: ElementList(app: app, elements: []))) }
        _ = await reading.answer(to: .text, on: ScreenLook(pictures: [], screens: [], list: ElementList(app: notes, elements: [])), isActing: true)
        XCTAssertEqual(pages.asked, ["text of \(PageOwner.app(notes))", "text of \(PageOwner.app(refunds))"])
    }

    /// Without a list nobody knew the app, and whatever was in front by then was read.
    func testWithoutAListItIsThePageOfTheMomentOfTheQuestion() async throws {
        let loop = loop(ScriptedBrain(["@do read page\n", "Here."]))
        let start = PageStart("Check my proof") { [safari] in [.app(safari)] }
        _ = try await loop.run(start.words, pictures: LoopKit.onePicture, canAct: false, page: start)
        XCTAssertEqual(pages.asked, ["text of \(PageOwner.app(safari))"])
    }

    /// They are busy with something else then, and nobody waits for that question.
    func testMacOSAsksNothingInTheMiddleOfATask() async throws {
        _ = try await loop(ScriptedBrain(["@do read html\n", "@do click e1\n@do read html\n", "Done."])).run("Buy it")
        XCTAssertEqual(pages.mayAsk, [true, false])
    }
}
