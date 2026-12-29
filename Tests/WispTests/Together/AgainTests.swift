import os
import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// "Say that again" shows everything once more, and does not only say it. Claude is not asked.
@MainActor
final class AgainTests: TogetherTestCase {
    /// The page in front, which can be scrolled or show something else.
    private struct Page {
        var scrolled: CGFloat = 0
        var lines: [(text: String, y: CGFloat)] = [
            ("Night trains are back in Europe", 200), ("Operators have opened thirty new routes", 300), ("The biggest cost is still track fees", 400),
            ("Most people sleep through it", 500),
        ]

        var read: ReadPage {
            ReadPage(size: CGSize(width: 1600, height: 1039), lines: lines.filter { $0.y - scrolled > 0 }.map { line in
                line.text.split(separator: " ").reduce(into: [ReadWord]()) { words, word in
                    words.append(ReadWord(String(word), CGRect(x: (words.last?.frame.maxX ?? 93) + 7, y: line.y - scrolled, width: CGFloat(word.count) * 9, height: 20)))
                }
            })
        }
    }

    private nonisolated static let sentences = ["It is about night trains.", "They run on thirty new routes.", "And the biggest cost is track fees."]
    private nonisolated static let answer = """
    @circle 100 200 108 20 "the subject"
    \(sentences[0])
    @circle 251 300 90 20 "how many"
    \(sentences[1])
    @circle 100 400 340 20 "the catch"
    \(sentences[2])

    """

    private let page = OSAllocatedUnfairLock(uncheckedState: Page())

    private func asked(_ text: String = answer, _ question: String = "What is this about?", then later: [String] = []) async throws -> AppState {
        reader = { [page] picture in
            // Only the laptop shows it.
            picture.size.height == 1039 ? page.withLockUnchecked { $0.read } : ReadPage(size: CGSize(width: 1600, height: 900), lines: [])
        }
        voice = patient(0.3)
        let app = try await wisp()
        for text in [text] + later { answer(text) }
        try await ask(app, question)
        try await eventually("all of it is drawn") { app.drawings.answer.queue.isEmpty }
        return app
    }

    /// The marks that were drawn anew, one after the other, as (label, x, y) in the picture.
    private func drawing(_ app: AppState, _ act: () async throws -> Void) async throws -> [String] {
        var seen: [String] = []
        let before = Set(app.drawings.screens.map(\.layer))
        let watching = app.drawings.$screens.sink { screens in
            for screen in screens where !before.contains(screen.layer) { for index in screen.seen.sorted() {
                let mark = screen.marks[index], place = mark.place?.origin ?? mark.reach?.origin ?? .zero
                let name = "\(mark.shown?.0 ?? "") \(Int(place.x)) \(Int(place.y))"
                if !seen.contains(name) { seen += [name] }
            } }
        }
        defer { watching.cancel() }
        try await act()
        return seen
    }

    func testTheSameMarksComeInTheSameOrderWithTheirWords() async throws {
        let app = try await asked(), before = heard.all, kept = app.conversation.exchanges.count
        XCTAssertEqual(before, Self.sentences)
        companion.forget()
        let seen = try await drawing(app) { try await askWisp(app, "Say that again") }
        XCTAssertEqual(seen, ["the subject 100 200", "how many 251 300", "the catch 100 400"])
        XCTAssertEqual(heard.all, before + before)
        XCTAssertEqual(companion.drawn, 3)
        XCTAssertEqual([StubAPI.questions.count, app.conversation.exchanges.count], [1, kept])
        XCTAssertEqual(app.drawings.boards.count, 0)
        XCTAssertEqual(marks(app), ["the catch"], "and the last one stays as long as ever")
        await app.shutdown()
    }

    func testAsOftenAsTheyLike() async throws {
        let app = try await asked()
        for _ in 0 ..< 2 {
            let seen = try await drawing(app) { try await askWisp(app, "Repeat that") }
            XCTAssertEqual(seen.count, 3, "\(seen)")
        }
        XCTAssertEqual(heard.all.count, 9)
        await app.shutdown()
    }

    /// The page was scrolled since, and the first line is out of view.
    func testAfterAScrollEachIsWhereItsThingIsNow() async throws {
        let app = try await asked()
        page.withLockUnchecked { $0.scrolled = 230 }
        let seen = try await drawing(app) { try await askWisp(app, "Say that again") }
        XCTAssertEqual(seen, ["how many 251 70", "the catch 100 170"])
        let board = try XCTUnwrap(app.drawings.boards.first)
        XCTAssertEqual(board.page?.lines.map(\.content.text), [Self.sentences[0]], "What cannot be marked can be read")
        XCTAssertEqual(heard.all.count, 6)
        await app.shelf.settle()
        XCTAssertFalse(app.shelf.entries.contains { $0.title == Drawings.titleForGone }, "Nobody wants to keep that")
        await app.shutdown()
    }

    /// Something else is in front by now. Nothing is marked on it.
    func testOnAnotherPageAllOfItStandsOnABoard() async throws {
        let app = try await asked()
        page.withLockUnchecked { $0.lines = [("Inbox", 200), ("Anna wrote to you", 300)] }
        companion.forget()
        let seen = try await drawing(app) {
            app.ask("Say that again")
            try await eventually("it comes back, because there is nothing where it flew to") { companion.homes.contains { $0 > 0 } }
            XCTAssertEqual(app.phase, .speaking, "and not only at the end")
            try await finish(app)
        }
        XCTAssertEqual(seen, [])
        XCTAssertEqual(app.drawings.boards.first?.page?.lines.map(\.content.text), Self.sentences)
        await app.shutdown()
    }

    /// The words stand on the page three times, so the line they are in says which.
    func testWordsThatAreThereSeveralTimesAreFoundByTheirLine() async throws {
        page.withLockUnchecked { $0.lines = [("The cost of sleep", 200), ("The cost of time", 300), ("The cost of tracks", 400)] }
        let app = try await asked("@circle 100 300 70 20 \"this one\"\nHere the cost is about time.\n")
        page.withLockUnchecked { $0.scrolled = 60 }
        let seen = try await drawing(app) { try await askWisp(app, "Say that again") }
        XCTAssertEqual(seen, ["this one 100 240"])
        await app.shutdown()
    }

    func testWithDrawingOffOnlyWhatWasPointedAtComes() async throws {
        let app = try await asked("@point 150 210 \"here\"\nIt begins up here.\n@circle 100 400 340 20 \"the catch\"\nAnd this is the catch.\n")
        app.defaults.set(false, forKey: Switch.drawings.rawValue)
        companion.forget()
        try await askWisp(app, "Say that again")
        XCTAssertEqual(companion.calls.filter { $0 == "draw" || $0.hasPrefix("fly") }, ["fly to here"])
        XCTAssertEqual(heard.all.count, 4)
        XCTAssertEqual(app.drawings.boards.count, 0)
        await app.shutdown()
    }

    /// The ember is on its way at once, and not only when it is known where everything is.
    func testTheEmberSetsOutAtOnce() async throws {
        let app = try await asked()
        let first = try XCTUnwrap(app.drawings.told.shown.first?.job)
        companion.forget()
        try await askWisp(app, "Say that again")
        XCTAssertEqual(companion.calls.first, "set out", "\(companion.calls)")
        XCTAssertTrue(TwoDisplays.laptop.frame.contains(first.rest))
        await app.shutdown()
    }

    // MARK: What it is the last answer

    /// It was stopped in the middle, and that far it comes again.
    func testAnAnswerThatWasStoppedComesAsFarAsItWas() async throws {
        voice = patient(0.5)
        let app = try await wisp()
        StubAPI.pace = 0.2
        answer("@circle 100 200 108 20 \"the subject\"\nIt is about night trains.\n", "@circle 251 300 90 20 \"how many\"\nThey run on thirty new routes.\n")
        StubAPI.script([["@circle 100 200 108 20 \"the subject\"\nIt is about night trains.\n", "@circle 251 300 90 20 \"how many\"\nThey run on thirty", " new routes.\n"]])
        app.ask("What is this about?")
        try await eventually("the second is written") { app.drawings.told.shown.count == 1 && app.drawings.answer.queue.waiting.count == 1 }
        app.cancel()
        let words = app.lastReply
        let seen = try await drawing(app) { try await askWisp(app, "Say that again") }
        XCTAssertEqual(seen.first, "the subject 100 200")
        XCTAssertEqual(seen.count, words.contains("thirty") ? 2 : 1, words)
        await app.shutdown()
    }

    /// Nothing of a question that failed was heard, so "that" is the answer before.
    func testAQuestionThatFailedChangesNothing() async throws {
        let app = try await asked()
        StubAPI.answer = []
        app.ask("And who wrote it?")
        try await eventually("it fails", within: 15) { if case .failed = app.phase { true } else { false } }
        let seen = try await drawing(app) { try await askWisp(app, "Say that again") }
        XCTAssertEqual(seen.count, 3, "\(seen)")
        await app.shutdown()
    }

    func testAfterForgettingNothingIsMarked() async throws {
        let app = try await asked()
        app.clearHistory()
        XCTAssertTrue(app.drawings.told.shown.isEmpty)
        await app.shutdown()
    }

    /// A board that they have closed is there again, because it was a part of it.
    func testABoardThatWasClosedComesBack() async throws {
        let app = try await asked("Two steps.\n@board flow \"How\"\n@node a \"One\"\n@node b \"Two\"\n@edge a b\nThat is all.\n")
        let board = try XCTUnwrap(app.drawings.boards.first)
        app.drawings.close(board.id)
        try await askWisp(app, "Say that again")
        XCTAssertEqual(app.drawings.boards.map(\.id), [board.id])
        XCTAssertEqual(app.drawings.boards.first?.board.ink.nodes.count, 2)
        await app.shutdown()
    }

    /// "Show me that again" is for Claude if there was nothing to see, and for a board that moves if that was shown last.
    func testShowMeAgainNeedsSomethingThatWasShown() async throws {
        let app = try await asked(then: ["It was Leonardo.\n", "Sure.\n"])
        let seen = try await drawing(app) { try await askWisp(app, "Show me that again") }
        XCTAssertEqual([seen.count, StubAPI.questions.count], [3, 1])
        try await ask(app, "Who painted that?")
        try await ask(app, "Show me again")
        XCTAssertEqual(heard.all.suffix(2), ["It was Leonardo.", "Sure."])
        XCTAssertEqual(StubAPI.questions.count, 3)
        await app.shutdown()
    }

    /// The keys are held in the middle of it, for something that has nothing to do with it.
    func testACommandInTheMiddleOnlyInterruptsIt() async throws {
        let app = try await asked()
        voice = patient(1, canPause: true)
        app.ask("Say that again")
        try await eventually("the first mark") { marks(app) == ["the subject"] }
        app.cancel()
        XCTAssertFalse(app.drawings.isPenBusy)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(app.drawings.answer.queue.isEmpty)
        await app.shutdown()
    }
}
