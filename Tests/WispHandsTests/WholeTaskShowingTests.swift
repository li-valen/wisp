import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// What becomes of an app that a task opens, for somebody who writes an essay meanwhile, or thinks about its next sentence.
@MainActor
final class WholeTaskShowingTests: XCTestCase {
    private let area = CGRect(x: 100, y: 100, width: 800, height: 600)
    private let mac = FakeMac()
    private var essay = MacNode(mac: FakeMac(), id: 0), note = MacNode(mac: FakeMac(), id: 0), notes = MacNode(mac: FakeMac(), id: 0)

    override func setUp() async throws {
        essay = mac.add("AXTextArea", "Essay", at: area, in: mac.addApp("Pages", "com.apple.iWork.Pages", window: "Essay"))
        notes = mac.addApp("Notes", "com.apple.Notes", window: "Groceries")
        note = mac.add("AXTextArea", "Note", at: area, in: notes)
        [essay, note].forEach(mac.putFocus)
    }

    private func kit(_ showing: Showing, _ script: @escaping ScriptedModel.Script) -> WholeTaskKit {
        let kit = WholeTaskKit(mac, model: ScriptedModel(script))
        kit.loop.settings.showing = showing
        return kit
    }

    private func texts() -> [String] { [mac.value(essay), mac.value(note)] }

    // MARK: - A tool for something else

    func testAnAppThatIsOnlyNeededIsUsedBehind() async throws {
        let kit = kit(.atTheEnd) { _, _, write in write("Sure.\n@do open \"Notes\"\n@do type \"Milk\"\n@do done \"Milk is on it.\"\n") }
        let outcome = try await kit.run("Put milk on my list")
        XCTAssertEqual(outcome, .done("Milk is on it."))
        mac.personTypes("The house")
        XCTAssertEqual(texts(), ["The house", "Milk"])
        XCTAssertEqual(kit.model.messages.count, 1, "and nothing is lost by that")
        XCTAssertEqual(kit.stage.behind, [], "What was done there is said by Claude")
    }

    func testIfOpeningItWasAllItComesForwardAtTheEnd() async throws {
        let kit = kit(.atTheEnd) { _, _, write in write("Sure.\n@do open \"Notes\"\n@do done \"There it is.\"\n") }
        _ = try await kit.run("Notes, please")
        XCTAssertEqual(mac.frontName, "Notes")
    }

    /// "What is on my list?" They hear it, and think about their next sentence. It makes no difference how Claude ends it, nor whether they have scrolled
    /// meanwhile. Nobody has asked where Notes is.
    func testWhatClaudeHasOnlyLookedAtStaysBehind() async throws {
        let mac = mac
        for (answer, outcome) in [("Milk and eggs.", HandsOutcome.answered), ("@do done \"Milk and eggs.\"\n", .done("Milk and eggs."))] {
            for hasScrolled in [false, true] {
                mac.lock.withLock { mac.items[essay.id]?.value = "" }
                let kit = kit(.atTheEnd) { turn, _, write in
                    if turn == 2, hasScrolled {
                        mac.personScrolls()
                        mac.personRests()
                    }
                    write(turn == 1 ? "Moment.\n@do open \"Notes\"\n" : answer)
                }
                let end = try await kit.run("What is on my list?")
                XCTAssertEqual(end, outcome)
                mac.personTypes("The house")
                XCTAssertEqual(texts(), ["The house", ""], answer)
                XCTAssertEqual(kit.stage.behind, [], answer)
            }
        }
    }

    /// "Open Notes" needs another look now and then, as while it starts.
    func testWhatTheyAskToSeeComesAlsoIfClaudeHasLookedAtIt() async throws {
        let mac = mac
        let kit = kit(.atOnce) { turn, _, write in
            if turn == 1 {
                mac.personScrolls()
                mac.personRests()
            }
            write(turn == 1 ? "Sure.\n@do open \"Notes\"\n" : "@do done \"There it is.\"\n")
        }
        _ = try await kit.run("Open Notes")
        XCTAssertEqual(mac.frontName, "Notes")
    }

    func testTheirOwnAppInFrontIsWorkedInAsEver() async throws {
        mac.bringUp(notes.id)
        let kit = kit(.atTheEnd) { _, _, write in write("Sure.\n@do open \"Notes\"\n@do type \"Milk\"\n@do done \"Milk is on it.\"\n") }
        let outcome = try await kit.run("Put milk on my list")
        XCTAssertEqual(outcome, .done("Milk is on it."))
        XCTAssertEqual(texts(), ["", "Milk"])
        XCTAssertEqual(kit.model.messages.count, 1)
    }

    // MARK: - They want to know something

    /// "What is on my list?" Their hands rest, so they look on, and it is marked where it stands.
    func testWhatAnswersAQuestionComesToSomebodyWhoLooksOn() async throws {
        let mac = mac, front = CallNotes()
        let kit = kit(.ifTheyRest) { turn, _, write in
            if turn == 2 { front.all.append(mac.frontName ?? "") }
            write(turn == 1 ? "Moment.\n@do open \"Notes\"\n" : "Milk and eggs.")
        }
        _ = try await kit.run("What is on my list?")
        XCTAssertEqual(front.all, ["Notes"])
    }

    /// Whoever has gone on gets a board, and the app stays behind to the end without a word about it.
    func testItStaysBehindForSomebodyWhoHasGoneOn() async throws {
        let mac = mac
        for goesOn in [{ mac.personTypes("One ") }, { mac.personScrolls() }] as [@Sendable () -> Void] {
            let kit = kit(.ifTheyRest) { turn, _, write in
                if turn == 1 { goesOn(); mac.personRests() }
                write(turn == 1 ? "Moment.\n@do open \"Notes\"\n" : "Milk and eggs.")
            }
            _ = try await kit.run("What is on my list?")
            XCTAssertEqual(mac.frontName, "Pages")
            XCTAssertEqual(kit.stage.behind, [])
        }
    }

    // MARK: - They have asked to see it

    func testWhatTheyAskToSeeComesAtOnce() async throws {
        let mac = mac, front = CallNotes()
        let kit = kit(.atOnce) { _, _, write in
            write("Sure.\n@do open \"Notes\"\n")
            try await Task.sleep(for: .milliseconds(400))
            front.all.append(mac.frontName ?? "")
            write("@do type \"Milk\"\n@do done \"There.\"\n")
        }
        _ = try await kit.run("Open Notes and write milk")
        XCTAssertEqual(front.all, ["Notes"])
        XCTAssertEqual(texts(), ["", "Milk"])
    }

    /// A pause in the middle of a sentence is no sign that they wait for it.
    func testItDoesNotComeOverSomebodyWhoHasTypedSince() async throws {
        let mac = mac
        let kit = kit(.atOnce) { _, _, write in
            mac.personTypes("One two three ")
            mac.personRests()
            write("Sure.\n@do open \"Notes\"\n@do done \"Notes is open.\"\n")
        }
        _ = try await kit.run("Open Notes")
        mac.personTypes("four ")
        XCTAssertEqual(texts(), ["One two three four ", ""])
        XCTAssertEqual(kit.stage.behind, ["Notes"], "They are told where it is")
        XCTAssertEqual(kit.stage.sight, .behind)
    }

    /// Whoever reads on with the wheel does something else, as with a click.
    func testSomebodyWhoOnlyScrollsIsReading() async throws {
        let mac = mac
        let kit = kit(.atOnce) { _, _, write in
            mac.personScrolls()
            write("Sure.\n@do open \"Notes\"\n@do type \"Milk\"\n@do done \"It is on the list.\"\n")
        }
        let outcome = try await kit.run("Open Notes and put milk on my list")
        XCTAssertEqual(outcome, .done("It is on the list."))
        XCTAssertEqual(mac.value(note), "Milk")
        XCTAssertEqual(mac.frontName, "Pages")
        XCTAssertEqual(kit.model.messages.count, 1, "That scroll was no use of Notes")
    }

    /// In full screen it is on another desktop, and nobody would know.
    func testSomebodyInFullScreenHearsWhereItIs() async throws {
        let mac = mac
        for (sight, showing) in [(Sight.elsewhere, Showing.atOnce), (.hidden, .atTheEnd)] {
            mac.lock.withLock { (mac.away, mac.minimized) = ([], []) }
            if sight == .elsewhere { mac.moveToAnotherDesktop(notes) } else { mac.lock.withLock { mac.minimized = [notes.id] } }
            let kit = kit(showing) { _, _, write in
                mac.personTypes("One ")
                mac.personRests()
                write("Sure.\n@do open \"Notes\"\n@do done \"Notes is open.\"\n")
            }
            _ = try await kit.run("Open Notes")
            XCTAssertEqual(mac.frontName, "Pages")
            XCTAssertEqual(kit.stage.behind, ["Notes"])
            XCTAssertEqual(kit.stage.sight, sight)
        }
    }
}
