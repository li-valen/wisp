import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// Items of the menu bar while the person has something else in front, by name and by shortcut.
final class BehindMenusTests: XCTestCase {
    // MARK: - Done from behind

    func testAShortcutPressesItsItem() async throws {
        let bench = BehindBench()
        bench.item("New Message", "cmd+n")
        bench.item("New Window", "cmd+shift+n")
        try await bench.begin()
        try await bench.press("cmd+shift+n")
        XCTAssertEqual(bench.done.all, ["New Window"])
        try await bench.press("cmd+n", times: 3)
        XCTAssertEqual(bench.done.all, ["New Window"] + Array(repeating: "New Message", count: 3))
        bench.assertNothingMoved()
    }

    func testAnItemIsPressedByItsName() async throws {
        let bench = BehindBench()
        bench.item("Get New Mail…", in: "Mailbox")
        try await bench.begin()
        try await bench.perform(.menu(["Mailbox", "get new mail"]))
        XCTAssertEqual(bench.done.all, ["Get New Mail…"])
        bench.assertNothingMoved()
    }

    func testBothReachAnotherDesktop() async throws {
        let bench = BehindBench()
        bench.item("New Message", "cmd+n")
        try await bench.begin { bench.mac.moveToAnotherDesktop(bench.mail) }
        try await bench.press("cmd+n", mayTakeFront: true)
        try await bench.perform(.menu(["File", "New Message"]), mayTakeFront: true)
        XCTAssertEqual(bench.done.all, ["New Message", "New Message"])
        bench.assertNothingMoved()
    }

    func testADialogCountsAsDone() async throws {
        let bench = BehindBench()
        bench.mac.addItem("Export…", KeyChord(.character("e"), .command), to: "File") { [mail = bench.mail] mac in
            mac.add("AXSheet", "Where to?", at: BehindBench.row(300), in: mail)
        }
        try await bench.begin()
        try await bench.press("cmd+e")
        bench.assertNothingMoved()
    }

    // MARK: - What still needs the front

    /// An app that is not active dims what is meant for its window. In a loan it works.
    func testAnItemForTheWindowGetsALoanAndNoneAcrossDesktops() async throws {
        let bench = BehindBench()
        bench.item("Close", "cmd+w", isForApp: false)
        try await bench.begin()
        await bench.assertFails(with: NeedsHands()) { try await bench.press("cmd+w") }
        await bench.assertFails(with: NeedsHands()) { try await bench.perform(.menu(["File", "Close"])) }
        XCTAssertEqual(bench.done.all, [])
        try await bench.perform(.menu(["File", "Close"]), mayTakeFront: true)
        XCTAssertEqual(bench.done.all, ["Close"])
        XCTAssertEqual(bench.mac.loans.filter { $0 == "forward" }.count, 1)
        bench.mac.moveToAnotherDesktop(bench.mail)
        await bench.assertFails(with: HandsFailure.onlyInFront) { try await bench.press("cmd+w", mayTakeFront: true) }
        await bench.assertFails(with: HandsFailure.onlyInFront) { try await bench.perform(.menu(["File", "Close"]), mayTakeFront: true) }
        XCTAssertEqual(bench.mac.frontName, "Pages")
        XCTAssertEqual(bench.mac.loans.filter { $0 == "forward" }.count, 1)
    }

    func testAShortcutThatNoItemHasIsDoneAsBefore() async throws {
        let bench = BehindBench()
        bench.item("New Message", "cmd+n")
        try await bench.begin()
        await bench.assertFails(with: NeedsHands()) { try await bench.press("cmd+k") }
        XCTAssertEqual(bench.done.all, [])
    }

    func testPastingIsLeftToTheFront() async throws {
        let bench = BehindBench()
        bench.item("Einsetzen", "cmd+v", in: "Bearbeiten")
        try await bench.begin()
        await bench.assertFails(with: NeedsHands()) { try await bench.press("cmd+v") }
        await bench.assertFails(with: NeedsHands()) { try await bench.perform(.menu(["Bearbeiten", "Einsetzen"])) }
        XCTAssertEqual(bench.done.all, [])
    }

    func testAnAppForPasswordsIsNotTouched() async throws {
        let bench = BehindBench(app: "Passwords", "com.apple.Passwords")
        bench.item("New Password", "cmd+n")
        try await bench.begin()
        await bench.assertFails(with: NeedsHands()) { try await bench.press("cmd+n") }
        await bench.assertFails(with: NeedsHands()) { try await bench.perform(.menu(["File", "New Password"])) }
        XCTAssertEqual(bench.done.all, [])
    }

    /// The new window would have their keys at once.
    func testInTheAppThatTheyUseItNeedsTheHands() async throws {
        let bench = BehindBench()
        bench.item("New Message", "cmd+n")
        let theirs = bench.mac.openWindow("Re: Rent", in: "Mail")
        try await bench.begin { bench.mac.personClicks(theirs) }
        await bench.assertFails(with: NeedsHands()) { try await bench.press("cmd+n") }
        XCTAssertEqual(bench.done.all, [])
    }

    /// Many apps do something about the window that had their keys last.
    func testTheWindowOfTheTaskGetsTheKeysOfItsAppFirst() async throws {
        let bench = BehindBench(), named = CallNotes()
        let theirs = bench.mac.openWindow("Re: Rent", in: "Mail")
        bench.mac.addItem("Archive", KeyChord(.character("e"), .command), to: "Message") { [mail = bench.mail] mac in
            named.all.append(mac.apps["Mail"]?.window == mail.id ? "ours" : "theirs")
            mac.change(mail) { $0.title = "Archived" }
        }
        try await bench.begin {
            bench.mac.personClicks(theirs)
            bench.mac.personGoes(to: "Pages")
            bench.mac.personRests()
        }
        try await bench.press("cmd+e")
        XCTAssertEqual(named.all, ["ours"])
        XCTAssertEqual(bench.mac.frontName, "Pages")
    }

    // MARK: - Saying so honestly

    func testNothingIsSaidToBeDoneThatNobodyCanSee() async throws {
        let bench = BehindBench()
        bench.item("Mark as Read", "cmd+u", shows: false)
        try await bench.begin()
        await bench.assertFails(with: HandsFailure.unseen) { try await bench.press("cmd+u") }
        XCTAssertEqual(bench.done.all, ["Mark as Read"], "it is never done twice by itself")
        await bench.assertFails(with: NeedsHands(), "the next time it goes another way") { try await bench.press("cmd+u") }
        XCTAssertEqual(bench.done.all, ["Mark as Read"])
    }

    func testAnItemThatHasTurnedIntoAnotherIsNotPressed() async throws {
        let bench = BehindBench()
        let item = bench.item("Archive", "cmd+e")
        try await bench.begin()
        try await bench.press("cmd+e")
        bench.mac.change(item) { $0.title = "Delete Forever" }
        let aim = try await bench.perform(.menu(["File", "Delete Forever"]))
        XCTAssertEqual(aim.context.name, "Delete Forever")
        try await bench.press("cmd+e")
        XCTAssertEqual(bench.done.all.count, 3, "it is aimed at anew, and judged by its new name")
    }

    // MARK: - Coming forward

    func testAnAppThatAnItemBringsForwardGoesBack() async throws {
        let bench = BehindBench()
        bench.mac.addItem("Show Activity", KeyChord(.character("0"), .command), to: "Window") { $0.switchTo("Mail") }
        try await bench.begin()
        try await bench.press("cmd+0")
        let end = ContinuousClock.now + .seconds(2)
        while bench.mac.frontName != "Pages", .now < end { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(bench.mac.frontName, "Pages")
        XCTAssertEqual(bench.mac.gaveBack, ["Pages"])
    }
}
