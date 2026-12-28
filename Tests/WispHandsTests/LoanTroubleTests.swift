import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// Whole tasks with a step that has to borrow the front, while something is not as it should be. The task works in Mail, and the person is in Pages.
@MainActor
final class LoanTroubleTests: XCTestCase {
    private let area = CGRect(x: 100, y: 300, width: 800, height: 300)
    private let new = KeyChord(.character("n"), .command)

    private struct Desk {
        let mac = FakeMac(), done = CallNotes()
        let mail, note, letter: MacNode

        init(_ area: CGRect, _ new: KeyChord) {
            mail = mac.addApp("Mail", "com.apple.mail", window: "Inbox", shortcuts: [new: { [done] _ in done.all.append("new") }])
            note = mac.add("AXTextArea", "Note", at: area, in: mail)
            letter = mac.add("AXTextArea", "Letter", at: area, in: mac.addApp("Pages", "com.apple.iWork.Pages", window: "Letter"))
            [note, letter].forEach(mac.putFocus)
        }
    }

    /// The person is in Pages with their hands at rest when the step comes.
    private func run(_ step: String, on desk: Desk, limits: HandsLimits = .standard, _ happens: @escaping FakeMac.Action = { _ in }) async throws -> WholeTaskKit {
        let mac = desk.mac
        let kit = WholeTaskKit(mac, limits: limits, model: ScriptedModel { turn, _, write in
            guard turn == 1 else { return write("Hm.") }
            mac.personGoes(to: "Pages")
            mac.personRests()
            happens(mac)
            write("@do \(step)\n")
        })
        _ = try await kit.run("Do it")
        return kit
    }

    /// What Claude saw beside the window of Mail, and what lies there now.
    func testAPixelBesideTheWindowIsNotClickedInTheirs() async throws {
        for step in ["click 900 300", "scroll 900 300 down 3", "drag 200 400 900 300"] {
            let desk = Desk(area, new), mac = desk.mac, pressed = CallNotes()
            mac.change(desk.mail) { $0.frame = CGRect(x: 0, y: 0, width: 600, height: 900) }
            mac.change(desk.note) { $0.frame = CGRect(x: 0, y: 300, width: 500, height: 300) }
            let pages = MacNode(mac: mac, id: mac.root(of: desk.letter.id))
            mac.add("AXButton", "Accept All Changes", at: CGRect(x: 800, y: 280, width: 200, height: 40), in: pages) { $0.act = { _ in pressed.all.append("theirs") } }
            let kit = try await run(step, on: desk)
            XCTAssertEqual(pressed.all, [], step)
            XCTAssertEqual(mac.postedToScreen, [], step)
            XCTAssertEqual(mac.dropped, [], step)
            XCTAssertTrue(kit.model.messages[1].hasPrefix("Steps: 1 failed (no longer there)"), "\(step): \(kit.model.messages[1])")
        }
    }

    /// It was asked, says "busy", and comes to the front long after everything was given back.
    func testAnAppThatComesForwardTooLateIsSentBack() async throws {
        let desk = Desk(area, new), mac = desk.mac
        let typing = Task.detached {
            while !mac.lock.withLock({ mac.loans.contains("let go") }) { try await Task.sleep(for: .milliseconds(2)) }
            for letter in "abcdefghij" {
                mac.personTypes(String(letter))
                try await Task.sleep(for: .milliseconds(100))
            }
        }
        _ = try await run("key cmd+n", on: desk) { $0.quirks.comesAfter = 0.75 }
        try await typing.value
        // One letter may slip through in the moment until it is noticed.
        let (theirs, slipped) = (mac.value(desk.letter), mac.value(desk.note))
        XCTAssertLessThanOrEqual(slipped.count, 1, slipped)
        XCTAssertEqual(theirs, "abcdefghij".filter { !slipped.contains($0) })
        XCTAssertEqual(mac.frontName, "Pages")
        XCTAssertEqual(desk.done.all, [])
    }

    /// It is that slow each time: what it was asked in the step before brings it up for this one, and the second request is still on its way when
    /// this one is done.
    func testAnAppThatWasAskedTwiceIsSentBackTheSecondTime() async throws {
        let desk = Desk(area, new), mac = desk.mac
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, _, write in
            if turn == 1 {
                mac.personGoes(to: "Pages")
                mac.personRests()
                mac.quirks.comesAfter = 0.75
            }
            write(turn <= 2 ? "@do key cmd+n\n" : "There.")
        })
        _ = try await kit.run("Do it")
        XCTAssertEqual(desk.done.all, ["new"])
        XCTAssertEqual(mac.loans.filter { $0 == "forward" }.count, 2)
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(mac.frontName, "Pages")
    }

    /// The task has gone on in another app by then.
    func testAnAppThatComesTooLateIsSentBackAlsoOnceTheTaskHasOpenedAnother() async throws {
        let desk = Desk(area, new), mac = desk.mac
        mac.addApp("Preview", "com.apple.Preview", window: "Offer.pdf")
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, _, write in
            if turn == 1 {
                mac.personGoes(to: "Pages")
                mac.personRests()
                mac.quirks.comesAfter = 1.3
            }
            write(turn == 1 ? "@do key cmd+n\n" : turn == 2 ? "@do open \"Preview\"\n@do key down\n" : "There.")
        })
        _ = try await kit.run("Do it")
        try await Task.sleep(for: .seconds(1.2))
        XCTAssertEqual(mac.frontName, "Pages")
        XCTAssertTrue(mac.gaveBack.contains("Pages"))
    }

    /// They press and click on in their own window meanwhile. That is no sign that they have gone to Mail.
    func testAnAppThatComesTooLateIsSentBackAlsoAfterAClickOfTheirs() async throws {
        let desk = Desk(area, new), mac = desk.mac
        let using = Task.detached {
            while !mac.lock.withLock({ mac.loans.contains("let go") }) { try await Task.sleep(for: .milliseconds(2)) }
            mac.personClicks(desk.letter)
        }
        _ = try await run("key cmd+n", on: desk) { $0.quirks.comesAfter = 1.4 }
        try await using.value
        try await Task.sleep(for: .milliseconds(1_400))
        XCTAssertEqual(mac.frontName, "Pages")
        mac.personTypes("x")
        XCTAssertEqual([mac.value(desk.letter), mac.value(desk.note)], ["x", ""])
    }

    /// They have changed apps right before it comes. What they pressed for that has brought up the other one.
    func testAnAppThatComesTooLateDoesNotTakeThemAwayFromWhereTheyHaveJustGone() async throws {
        let desk = Desk(area, new), mac = desk.mac
        mac.addApp("Slack", "com.tinyspeck.slackmacgap", window: "general")
        let using = Task.detached {
            while !mac.lock.withLock({ mac.loans.contains("let go") }) { try await Task.sleep(for: .milliseconds(2)) }
            try await Task.sleep(for: .milliseconds(500))
            mac.personGoes(to: "Slack")
        }
        _ = try await run("key cmd+n", on: desk) { $0.quirks.comesAfter = 1.35 }
        try await using.value
        try await Task.sleep(for: .milliseconds(900))
        XCTAssertEqual(mac.frontName, "Slack")
    }

    /// The task has borrowed the front for Preview, and they click into Mail the moment it is over. Mail was borrowed before that.
    func testAnAppThatTheyGoToRightAfterALoanStays() async throws {
        let desk = Desk(area, new), mac = desk.mac
        mac.addApp("Preview", "com.apple.Preview", window: "Offer.pdf")
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, _, write in
            guard turn == 1 else { return write("There.") }
            mac.personGoes(to: "Pages")
            mac.personRests()
            write("@do key cmd+n\n@do open \"Preview\"\n@do key cmd+n\n")
        })
        let using = Task.detached {
            while mac.lock.withLock({ mac.loans.filter { $0 == "let go" }.count }) < 2 { try await Task.sleep(for: .milliseconds(2)) }
            try await Task.sleep(for: .milliseconds(60))
            mac.personClicks(desk.note)
        }
        _ = try await kit.run("Do it")
        try await using.value
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(mac.frontName, "Mail")
    }

    /// They swipe to Pages right before the loan, which waits for that. What they did before a loan has not brought up anything after it.
    func testALoanWaitsForSomebodyWhoHasJustChangedDesktops() async throws {
        let desk = Desk(area, new), mac = desk.mac, forward = CallNotes()
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, _, write in
            guard turn == 1 else { return write("There.") }
            mac.personSwipes(to: "Pages", toldAfter: 0)
            try await Task.sleep(for: .milliseconds(20))
            mac.lock.withLock { mac.onLoan = { mac in forward.all.append(mac.touches.change.map { $0.duration(to: .now) >= HandsTiming.rest } == true ? "rested" : "at once") } }
            write("@do key cmd+n\n")
        })
        _ = try await kit.run("Do it")
        XCTAssertEqual([forward.all, desk.done.all], [["rested"], ["new"]])
    }

    /// Whoever goes there stays there.
    func testAnAppThatTheyHaveGoneToAfterALoanIsNotSentBack() async throws {
        let desk = Desk(area, new), mac = desk.mac
        let using = Task.detached {
            while !mac.lock.withLock({ mac.loans.contains("let go") }) { try await Task.sleep(for: .milliseconds(2)) }
            try await Task.sleep(for: .milliseconds(100))
            mac.personGoes(to: "Mail")
        }
        _ = try await run("key cmd+n", on: desk) { $0.quirks.comesAfter = 9 }
        try await using.value
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(mac.frontName, "Mail")
    }

    /// The window took its time to come, and so the browser that the shortcut opens is there more than two seconds after the step has begun.
    func testWhatALoanBringsUpHasItsTimeFromTheEndOfTheLoan() async throws {
        let desk = Desk(area, new), mac = desk.mac
        mac.addApp("Safari", "com.apple.Safari", window: "News")
        mac.lock.withLock {
            mac.apps["Mail"]?.shortcuts[new] = { mac in DispatchQueue.global().asyncAfter(deadline: .now() + 1.8) { mac.switchTo("Safari") } }
        }
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, _, write in
            guard turn == 1 else { return write("There it is.") }
            mac.personGoes(to: "Pages")
            mac.personRests()
            mac.quirks.comesAfter = 0.4
            try await Task.sleep(for: .milliseconds(700))
            write("@do key cmd+n\n")
            try await Task.sleep(for: .milliseconds(2_700))
            write("@do key down\n")
        })
        _ = try await kit.run("Open the page")
        XCTAssertEqual([mac.frontName ?? "", "\(mac.gaveBack)"], ["Pages", "[\"Pages\", \"Pages\"]"], "after the loan, and after the browser")
        XCTAssertTrue(kit.model.messages[1].contains("App: Safari"), kit.model.messages[1])
    }

    /// "Busy" only says that it has the request. Then it is there in time.
    func testAnAppThatIsBusyForAMomentIsWaitedFor() async throws {
        let desk = Desk(area, new), mac = desk.mac
        let kit = try await run("key cmd+n", on: desk) { $0.quirks.comesAfter = 0.15 }
        XCTAssertEqual(desk.done.all, ["new"])
        XCTAssertTrue(kit.model.messages[1].hasPrefix("Steps: all done."), kit.model.messages[1])
        XCTAssertEqual(mac.frontName, "Pages")
    }

    /// No tap hears a key once the terminal is in front.
    func testAWindowThatProtectsTypingGetsNoneOfTheirKeys() async throws {
        let desk = Desk(area, new), mac = desk.mac
        let kit = try await run("key cmd+n", on: desk) { mac in
            mac.quirks.protecting = "Mail"
            mac.onLoan = { mac in DispatchQueue.global().asyncAfter(deadline: .now() + 0.04) { mac.personTypes("rm") } }
        }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual([mac.value(desk.letter), mac.value(desk.note)], ["rm", ""])
        XCTAssertEqual(desk.done.all, [])
        XCTAssertTrue(kit.model.messages[1].hasPrefix("Steps: 1 failed (needs its window in front"), kit.model.messages[1])
    }

    /// Its menu takes longer to read than their keys may be held. In an app that is not active a menu item says "ok" and does nothing.
    func testAMenuItemThatComesTooLateIsNotSaidToBeDone() async throws {
        let desk = Desk(area, new), mac = desk.mac, chosen = CallNotes()
        mac.addMenu("File", (0..<12).map { ("Item \($0)", nil) } + [("Export", nil)]) { chosen.all.append($0) }
        let kit = try await run("menu \"File > Export\"", on: desk) { $0.quirks.itemTime = 0.15 }
        XCTAssertEqual(chosen.all, [])
        XCTAssertTrue(kit.model.messages[1].hasPrefix("Steps: 1 failed (it had to give the keyboard back"), kit.model.messages[1])
        XCTAssertEqual(mac.loans.filter { $0 == "hold" }.count, 1, "trying again would take as long")
        let end = try XCTUnwrap(mac.loans.firstIndex(of: "let go"))
        XCTAssertEqual(Array(mac.loans[end...].prefix(2)), ["let go", "front Pages"])
    }

    /// They have pressed cmd+space and think about what to look for.
    func testSpotlightKeepsTheKeyboard() async throws {
        let desk = Desk(area, new), mac = desk.mac
        _ = try await run("key cmd+n", on: desk, limits: HandsLimits(patience: .milliseconds(900))) { mac in
            mac.quirks.isSpotlightOpen = true
            for delay in [0.2, 0.4] { DispatchQueue.global().asyncAfter(deadline: .now() + delay) { mac.personTypes("a") } }
        }
        XCTAssertEqual(mac.quirks.searched, "aa")
        XCTAssertEqual([mac.value(desk.letter), mac.value(desk.note)], ["", ""])
        XCTAssertEqual(mac.loans, [])
    }

    // MARK: - The window is in front

    /// The panel stays open while something is typed in it. A click elsewhere would close it, and the rest of the question would go to Mail.
    func testWithWispsPanelOpenNothingGoesToTheScreen() async throws {
        for step in ["click 150 400", "scroll down 1", "type \"x\"", "drag 200 400 300 400"] {
            let desk = Desk(area, new), mac = desk.mac
            for isPanel in [true, false] {
                if isPanel { mac.openOwnPanel(true) } else { mac.quirks.isSpotlightOpen = true }
                let kit = WholeTaskKit(mac, limits: HandsLimits(patience: .milliseconds(600)), model: ScriptedModel { turn, _, write in
                    write(turn == 1 ? "@do \(step)\n" : "no")
                })
                _ = try await kit.run("Do it")
                XCTAssertEqual(mac.postedToScreen, [], "\(step), panel \(isPanel)")
                mac.openOwnPanel(false)
            }
        }
    }

    /// Somebody who watches with a hand on the mouse, which moves a little now and then.
    func testAHandOnTheMouseDoesNotHoldUpAClick() async throws {
        let desk = Desk(area, new), mac = desk.mac
        let kit = WholeTaskKit(mac, limits: HandsLimits(patience: .seconds(4)), model: ScriptedModel { turn, _, write in
            write(turn == 1 ? "@do click 300 350\n@do done \"There.\"\n" : "It did not work.")
        })
        let moving = move(mac, every: .milliseconds(220))
        defer { moving.cancel() }
        let begin = ContinuousClock.now, outcome = try await kit.run("Click there")
        XCTAssertEqual(outcome, .done("There."))
        XCTAssertLessThan(begin.duration(to: .now), .seconds(1.5))
    }

    /// The window was in front all the time, so that is not what Claude hears.
    func testAMouseThatNeverRestsIsGivenAsTheReason() async throws {
        let desk = Desk(area, new), mac = desk.mac
        let kit = WholeTaskKit(mac, limits: HandsLimits(patience: .milliseconds(700)), model: ScriptedModel { turn, _, write in
            write(turn == 1 ? "@do click 300 350\n" : "It did not work.")
        })
        let moving = move(mac, every: .milliseconds(20))
        defer { moving.cancel() }
        _ = try await kit.run("Click there")
        XCTAssertTrue(kit.model.messages[1].hasPrefix("Steps: 1 failed (they kept moving the mouse"), kit.model.messages[1])
        XCTAssertEqual(mac.postedToScreen, [])
    }

    private func move(_ mac: FakeMac, every time: Duration) -> Task<Void, Never> {
        Task.detached {
            var x = 1000.0
            while !Task.isCancelled {
                x += 1
                mac.personMoves(to: CGPoint(x: x, y: 900))
                do { try await Task.sleep(for: time) } catch { return }
            }
        }
    }
}
