import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// Whole tasks while somebody uses the same Mac: in the window that Wisp works in, or in another one.
@MainActor
final class WholeTaskPersonTests: XCTestCase {
    /// Notes with a note and a button, in front, and Pages with a letter.
    private struct Desk {
        let mac = FakeMac(), pressed = CallNotes()
        let notes, note, letter: MacNode

        init() {
            let place = CGRect(x: 100, y: 100, width: 800, height: 700)
            notes = mac.addApp("Notes", "com.apple.Notes", window: "Groceries")
            note = mac.add("AXTextArea", "Note", at: place, in: notes)
            mac.add("AXButton", "Share", at: CGRect(x: 100, y: 20, width: 100, height: 24), in: notes) { [pressed] in
                $0.act = { _ in pressed.all.append("shared") }
            }
            letter = mac.add("AXTextArea", "Letter", at: place, in: mac.addApp("Pages", "com.apple.iWork.Pages", window: "Letter"))
            mac.putFocus(on: note)
            mac.putFocus(on: letter)
        }
    }

    private let desk = Desk()
    private var mac: FakeMac { desk.mac }

    // MARK: - In the window of the task

    func testSomebodyWhoTypesInTheWindowIsWaitedForAndClaudeLooksAgain() async throws {
        let mac = mac, stopped = CallTimes()
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            if turn == 1 {
                mac.personTypes("Bread")
                DispatchQueue.global().asyncAfter(deadline: .now() + 0.4) {
                    mac.personTypes(".")
                    stopped.note()
                }
            }
            write("@do type \(message.id(of: "area")) \"Milk\"\n@do done \"There.\"\n")
        })
        let outcome = try await kit.run("Add milk")
        XCTAssertEqual(outcome, .done("There."))
        XCTAssertEqual(kit.model.messages.count, 2)
        XCTAssertTrue(kit.model.messages[1].hasPrefix("Steps: 1-2 not run."), "that is no failure: \(kit.model.messages[1])")
        XCTAssertTrue(kit.model.messages[1].contains("Bread."), "it sees what they wrote")
        XCTAssertEqual(mac.value(desk.note), "Bread.Milk")
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(stopped.first).duration(to: try XCTUnwrap(mac.firstPost)), HandsTiming.rest)
    }

    func testAScrollInTheWindowMeansANewLook() async throws {
        let mac = mac
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            if turn == 1 { mac.personScrolls() }
            write("@do type \"Milk\"\n@do done \"There.\"\n")
        })
        let outcome = try await kit.run("Add milk")
        XCTAssertEqual(outcome, .done("There."), "a scroll does not move the cursor")
        XCTAssertEqual(kit.model.messages.count, 2)
    }

    func testTypingInAnotherAppHoldsNothingUp() async throws {
        let mac = mac
        let kit = WholeTaskKit(mac, model: ScriptedModel { _, message, write in
            mac.personGoes(to: "Pages")
            mac.personTypes("Dear Ann")
            write("@do type \"Milk\"\n@do click \(message.id(of: "button"))\n@do done \"There.\"\n")
        })
        let begin = ContinuousClock.now
        let outcome = try await kit.run("Add milk and share it")
        XCTAssertEqual(outcome, .done("There."))
        XCTAssertLessThan(begin.duration(to: .now), HandsTiming.rest)
        XCTAssertEqual([mac.value(desk.note), mac.value(desk.letter)], ["Milk", "Dear Ann"])
        XCTAssertEqual(desk.pressed.all, ["shared"])
        XCTAssertEqual(mac.postedToScreen, [])
        XCTAssertEqual(kit.stage.waits, [])
    }

    /// Without the panel their words would go to the app in front. They belong to Wisp and disturb nothing.
    func testTypingInWispsOwnPanelHoldsNothingUp() async throws {
        let mac = mac
        let kit = WholeTaskKit(mac, model: ScriptedModel { _, _, write in
            mac.openOwnPanel(true)
            mac.personPresses(KeyChord(.character("x")))
            write("@do type \"Milk\"\n@do done \"There.\"\n")
        })
        let outcome = try await kit.run("Add milk")
        XCTAssertEqual(outcome, .done("There."))
        XCTAssertEqual(kit.model.messages.count, 1)
    }

    func testTheClockStandsStillMeanwhile() async throws {
        let mac = mac
        let kit = WholeTaskKit(mac, limits: HandsLimits(time: .milliseconds(700)), model: ScriptedModel { turn, message, write in
            if turn == 1 { mac.personTypes("Bread") }
            write("@do type \(message.id(of: "area")) \"Milk\"\n@do done \"There.\"\n")
        })
        let outcome = try await kit.run("Add milk")
        XCTAssertEqual(outcome, .done("There."))
    }

    func testAYesByClickDoesNotEndTheReply() async throws {
        let mac = mac
        let kit = WholeTaskKit(mac, model: ScriptedModel { _, message, write in
            write("@do click \(message.id(of: "button")) sends\n@do done \"Shared.\"\n")
        })
        kit.stage.onConfirm = { _ in
            mac.lock.withLock { (mac.touches.input, mac.touches.change) = (.now, .now) }
            return true
        }
        let outcome = try await kit.run("Share it")
        XCTAssertEqual(outcome, .done("Shared."))
        XCTAssertEqual(kit.model.messages.count, 1)
    }

    /// Whenever Claude has looked, they have written on.
    func testAfterThreeLooksWithoutAStepTheTaskSaysThatTheWindowIsInUse() async throws {
        let mac = mac
        let kit = WholeTaskKit(mac, model: ScriptedModel { _, message, write in
            mac.personTypes("x")
            write("@do type \(message.id(of: "area")) \"Milk\"\n")
        })
        let outcome = try await kit.run("Add milk")
        XCTAssertEqual(outcome, .gaveUp(.busy))
        XCTAssertEqual(kit.model.messages.count, 3)
        XCTAssertEqual(mac.value(desk.note), "xxx")
        XCTAssertEqual(kit.stage.waits, [.window, nil], "said at once from the second time on")
    }

    func testSomebodyWhoNeverPausesEndsTheTask() async throws {
        let mac = mac
        let kit = WholeTaskKit(mac, limits: HandsLimits(patience: .milliseconds(600)), model: ScriptedModel { _, message, write in
            mac.personTypes("x")
            write("@do type \(message.id(of: "area")) \"Milk\"\n")
        })
        let outcome = try await kit.run("Add milk")
        XCTAssertEqual(outcome, .gaveUp(.busy))
        XCTAssertEqual(mac.posted, [])
    }

    /// A shortcut waits for their hands, and they come over and write in the very window. Nothing has failed, but Claude does not know of it.
    func testSomebodyWhoUsesTheWindowWhileAStepWaitsIsSeenFirst() async throws {
        let mac = mac, notes = desk.notes, note = desk.note
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            guard turn == 1 else { return write("You did it yourself.") }
            mac.personGoes(to: "Pages")
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.4) {
                mac.personClicks(notes)
                mac.putFocus(on: note)
                mac.personTypes("Bread")
            }
            write("@do key cmd+n\n@do type \"Milk\"\n")
        })
        _ = try await kit.run("A new note with milk")
        XCTAssertTrue(kit.model.messages[1].hasPrefix("Steps: 1-2 not run.\n\nThey typed or clicked in your window"), kit.model.messages[1])
        XCTAssertTrue(kit.model.messages[1].contains("Bread"), kit.model.messages[1])
        XCTAssertEqual(mac.posted, [])
    }

    /// They add something to the note and are gone again before the next step.
    func testWhatTheyLeftInTheWindowIsSeenBeforeAnythingIsTypedThere() async throws {
        let mac = mac, notes = desk.notes, note = desk.note
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            switch turn {
            case 1:
                write("@do key cmd+down\n")
                try await Task.sleep(for: .milliseconds(300))
                mac.personClicks(notes)
                mac.putFocus(on: note)
                mac.personTypes("Bread")
                mac.personGoes(to: "Pages")
                mac.personTypes("Dear Ann")
                write("@do type \"Milk\"\n")
            case 2: write("@do key cmd+down\n@do type \", milk\"\n@do done \"There.\"\n")
            default: XCTFail("turn \(turn)")
            }
        })
        let outcome = try await kit.run("Add milk")
        XCTAssertEqual(outcome, .done("There."))
        XCTAssertTrue(kit.model.messages[1].hasPrefix("Steps: 1 done, 2 not run."), kit.model.messages[1])
        XCTAssertTrue(kit.model.messages[1].contains("Bread"), kit.model.messages[1])
        XCTAssertEqual([mac.value(note), mac.value(desk.letter)], ["Bread, milk", "Dear Ann"])
        XCTAssertEqual(kit.stage.waits, [], "nobody is waited for")
    }

    /// The step is done, and they go on writing there. Whatever Claude gets has to be all of it, and not half a word.
    func testNobodyIsLookedAtInTheMiddleOfAWord() async throws {
        let mac = mac, note = desk.note
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, _, write in
            guard turn == 1 else { return write("I see.") }
            write("@do scroll down 1\n")
            _ = Task {
                try await Task.sleep(for: .milliseconds(20))
                for part in ["Bre", "ad ", "and", " bu", "tter"] {
                    mac.personTypes(part)
                    try await Task.sleep(for: .milliseconds(300))  // the screen is quiet in between
                }
            }
            try await Task.sleep(for: .milliseconds(200))
        })
        _ = try await kit.run("Look at it")
        XCTAssertEqual(mac.value(note), "Bread and butter")
        XCTAssertTrue(kit.model.messages[1].contains("Bread and butter"), kit.model.messages[1])
    }

    // MARK: - What is theirs

    func testTextDoesNotGoToACursorThatThePersonHasPlaced() async throws {
        let mac = mac
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            switch turn {
            case 1:
                mac.personTypes("Bread")
                write("@do type \"Milk\"\n")
            case 2: write("@do type \"Milk\"\n")
            case 3: write("@do key cmd+down\n@do type \"Milk\"\n@do done \"There.\"\n")
            default: XCTFail("turn \(turn)")
            }
        })
        let outcome = try await kit.run("Add milk")
        XCTAssertEqual(outcome, .done("There."))
        XCTAssertTrue(kit.model.messages[2].hasPrefix("Steps: 1 failed (they moved the cursor"), kit.model.messages[2])
        XCTAssertEqual(mac.value(desk.note), "BreadMilk")
    }

    func testWispNeitherPastesNorReplacesWhatThePersonCopied() async throws {
        let mac = mac, copy = KeyChord(.character("c"), .command)
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            switch turn {
            case 1:
                write("@do key cmd+c\n")
                try await Task.sleep(for: .milliseconds(300))
                mac.personGoes(to: "Pages")
                mac.personPresses(copy)
                write("@do key cmd+v\n")
            case 2: write("@do key cmd+c\n")
            default: write("You have copied something else.")
            }
        })
        mac.copies = 5
        _ = try await kit.run("Copy it twice")
        XCTAssertTrue(kit.model.messages[1].hasPrefix("Steps: 1 done, 2 failed (the clipboard is theirs"), kit.model.messages[1])
        XCTAssertTrue(kit.model.messages[2].hasPrefix("Steps: 1 failed (the clipboard is theirs"), kit.model.messages[2])
        XCTAssertEqual(mac.postedToScreen.count, 2, "its own copy, at the beginning")
        XCTAssertEqual(mac.copies, 7)
    }

    func testWispPastesWhatWasCopiedBeforeTheTaskAndWhatItCopiedItself() async throws {
        let mac = mac, pasted = CallNotes()
        mac.lock.withLock { mac.apps["Notes"]?.shortcuts[KeyChord(.character("v"), .command)] = { _ in pasted.all.append("pasted") } }
        mac.copies = 5
        let kit = WholeTaskKit(mac, model: ScriptedModel { _, _, write in
            write("@do key cmd+v\n@do key cmd+c\n@do key cmd+v\n@do done \"Twice.\"\n")
        })
        let outcome = try await kit.run("Paste it")
        XCTAssertEqual(outcome, .done("Twice."))
        XCTAssertEqual(pasted.all.count, 2)
    }

    // MARK: - Opening an app

    func testSomebodyWhoGoesOnTypingKeepsTheFrontWhenAnAppIsOpened() async throws {
        let mac = mac
        mac.bringUp(mac.root(of: desk.letter.id))
        let kit = WholeTaskKit(mac, model: ScriptedModel { _, _, write in
            mac.personTypes("Dear Ann")
            write("@do open \"Notes\"\n@do type \"Milk\"\n@do done \"There.\"\n")
        })
        let outcome = try await kit.run("Open Notes and add milk")
        XCTAssertEqual(outcome, .done("There."))
        XCTAssertEqual([mac.value(desk.note), mac.value(desk.letter)], ["Milk", "Dear Ann"])
        XCTAssertEqual(mac.frontName, "Pages")
        XCTAssertEqual(mac.gaveBack, [], "it never lost it")
    }

    /// From a full-screen app. Accessibility names no window there, and that is no reason to open it once more.
    func testAnAppOpenedOnAnotherDesktopIsNotOpenedAgain() async throws {
        let mac = mac
        mac.bringUp(mac.root(of: desk.letter.id))
        mac.moveToAnotherDesktop(desk.notes)
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            guard turn == 1 else { return write("It is on another desktop.") }
            mac.personTypes("Dear Ann")
            write("@do open \"Notes\"\n")
        })
        let outcome = try await kit.run("Open Notes")
        XCTAssertEqual(outcome, .answered)
        XCTAssertTrue(kit.model.messages[1].hasPrefix("Steps: all done."), kit.model.messages[1])
        XCTAssertTrue(kit.model.messages[1].contains("App: Notes"), kit.model.messages[1])
        XCTAssertEqual(mac.frontName, "Pages")
    }

    // MARK: - What Claude sees

    private func pictures(isChromium: Bool = false, _ happens: @escaping FakeMac.Action) async throws -> (WholeTaskKit, last: [String]) {
        let mac = mac
        if isChromium { mac.lock.withLock { mac.apps["Notes"]?.isChromium = true } }
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, _, write in
            guard turn == 1 else { return write("I see.") }
            happens(mac)
            write("@do scroll down 1\n")
        })
        _ = try await kit.run("Look at it")
        return (kit, kit.model.pictures.last ?? [])
    }

    /// Whatever the person has in front is none of its business.
    func testBehindItIsTheWindowOfTheTaskAndNothingElse() async throws {
        let inFront = try await pictures { _ in }.last
        XCTAssertEqual(inFront, ["The only screen"])
        let behind = try await pictures { $0.personGoes(to: "Pages") }.last
        XCTAssertEqual(behind, ["Window \(desk.notes.id)"])
    }

    func testAWindowThatNobodyCanSeeGivesAListWithoutAPicture() async throws {
        let mac = mac, notes = desk.notes
        let asleep = try await pictures {
            $0.letsWake = false
            $0.personGoes(to: "Pages")
        }
        XCTAssertEqual(asleep.last, [], "it would show what was there before")
        XCTAssertTrue(asleep.0.model.messages[1].contains("button \"Share\""), "but the list is right")
        mac.letsWake = true
        mac.bringUp(notes.id)
        let hidden = try await pictures {
            $0.minimized = [notes.id]
            $0.personGoes(to: "Pages")
        }
        XCTAssertEqual(hidden.last, [])
        XCTAssertTrue(hidden.0.model.messages[1].contains("button \"Share\""))
    }

    /// No stream wakes a window that lies under another one of the same browser.
    func testAWindowUnderAnotherOneOfTheSameBrowserIsNotShown() async throws {
        let other = mac.openWindow("Mail", in: "Notes")
        mac.bringUp(desk.notes.id)
        let covered = try await pictures(isChromium: true) { $0.personClicks(other) }
        XCTAssertEqual(covered.last, [])
        XCTAssertGreaterThan(mac.refreshes, 0)
    }

    /// Chromium does not say when a page changes by itself.
    func testBehindAPageIsLookedAtOnceTwoListsAreTheSame() async throws {
        let notes = desk.notes, lists = CallNotes()
        let kit = try await pictures(isChromium: true) { mac in
            mac.personGoes(to: "Pages")
            // The first list comes too early, and the second one as well.
            mac.onList = { mac in
                lists.all.append("list")
                guard let name = [2: "Loading", 3: "Pay now"][lists.all.count] else { return }
                mac.add("AXButton", name, at: CGRect(x: 300, y: 20, width: 90, height: 24), in: notes)
            }
        }.0
        XCTAssertEqual(lists.all.count, 4)
        XCTAssertTrue(kit.model.messages[1].contains("Loading"), kit.model.messages[1])
        XCTAssertTrue(kit.model.messages[1].contains("Pay now"), kit.model.messages[1])
    }

    /// Without a picture nobody can name a place on it.
    func testWithoutAPictureNoPixelIsClicked() async throws {
        let mac = mac
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            switch turn {
            case 1:
                mac.letsWake = false
                mac.personGoes(to: "Pages")
                write("@do scroll down 1\n")
            case 2: write("@do click 150 32\n")
            default: write("I can't see it.")
            }
        })
        _ = try await kit.run("Share it")
        XCTAssertTrue(kit.model.messages[2].hasPrefix("Steps: 1 failed (no picture"), kit.model.messages[2])
        XCTAssertEqual(desk.pressed.all, [])
    }
}
