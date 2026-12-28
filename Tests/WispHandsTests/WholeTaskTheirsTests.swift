import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// Whole tasks: whose clipboard it is, and who gets to see what was opened.
@MainActor
final class WholeTaskTheirsTests: XCTestCase {
    private let area = CGRect(x: 100, y: 100, width: 800, height: 600)
    private let button = CGRect(x: 100, y: 20, width: 120, height: 24)

    // MARK: - The clipboard

    /// They copy a password in their own app while a click of Wisp's settles.
    func testWhatTheyCopyDuringAStepIsNotPasted() async throws {
        let mac = FakeMac(), pasted = CallNotes(), copy = KeyChord(.character("c"), .command)
        let notes = mac.addApp("Notes", "com.apple.Notes", window: "Groceries", shortcuts: [
            KeyChord(.character("v"), .command): { _ in pasted.all.append("pasted") },
        ])
        mac.putFocus(on: mac.add("AXTextArea", "Note", at: area, in: notes))
        mac.add("AXButton", "Bold", at: button, in: notes) {
            $0.act = { mac in DispatchQueue.global().asyncAfter(deadline: .now() + 0.02) { mac.personPresses(copy) } }
        }
        mac.putFocus(on: mac.add("AXTextArea", "Letter", at: area, in: mac.addApp("Pages", "com.apple.iWork.Pages", window: "Letter")))
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            guard turn == 1 else { return write("You have copied something.") }
            write("@do key cmd+c\n")
            try await Task.sleep(for: .milliseconds(300))
            mac.personGoes(to: "Pages")
            write("@do click \(message.id(of: "button \"Bold\""))\n@do key cmd+v\n")
        })
        _ = try await kit.run("Copy it into the note")
        XCTAssertEqual(mac.copies, 2)
        XCTAssertEqual(pasted.all, [])
        XCTAssertTrue(kit.model.messages[1].hasPrefix("Steps: 1-2 done, 3 failed (the clipboard is theirs"), kit.model.messages[1])
    }

    /// They type on once their keyboard is theirs again. That does not make what Wisp has copied theirs.
    func testWhatWispHasCopiedStaysItsOwnWhileTheyType() async throws {
        let mac = FakeMac(), pasted = CallNotes(), button = button
        let notes = mac.addApp("Notes", "com.apple.Notes", window: "Groceries", shortcuts: [
            KeyChord(.character("v"), .command): { _ in pasted.all.append("pasted") },
        ])
        mac.putFocus(on: mac.add("AXTextArea", "Note", at: area, in: notes))
        mac.add("AXButton", "Copy link", at: button, in: notes) { $0.act = { $0.copies += 1 } }
        let letter = mac.add("AXTextArea", "Letter", at: area, in: mac.addApp("Pages", "com.apple.iWork.Pages", window: "Letter"))
        mac.putFocus(on: letter)
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            guard turn == 1 else { return write("Hm.") }
            mac.personGoes(to: "Pages")
            mac.personRests()
            write("@do click \(message.id(of: "button \"Copy link\""))\n")
            try await Task.sleep(for: .milliseconds(150))
            mac.personTypes("Dear Ann")
            write("@do key cmd+v\n@do done \"There.\"\n")
        })
        let outcome = try await kit.run("Put the link into the note")
        XCTAssertEqual(outcome, .done("There."))
        XCTAssertEqual(pasted.all, ["pasted"])
    }

    /// The words for it are known in a few languages only. The letter of the shortcut is the same in most.
    func testAMenuItemIsKnownByItsShortcutInAnyLanguage() async throws {
        let mac = FakeMac(), chosen = CallNotes()
        let notes = mac.addApp("Notes", "com.apple.Notes", window: "Spesa")
        mac.putFocus(on: mac.add("AXTextArea", "Nota", at: area, in: notes))
        mac.addMenu("Modifica", [("Duplica", "D"), ("Copia", "C"), ("Incolla", "V")]) { chosen.all.append($0) }
        mac.addApp("Pages", "com.apple.iWork.Pages", window: "Lettera")
        for item in ["Copia", "Incolla", "Duplica"] {
            mac.bringUp(notes.id)
            let kit = WholeTaskKit(mac, model: ScriptedModel { turn, _, write in
                guard turn == 1 else { return write("Hai copiato qualcosa.") }
                mac.personGoes(to: "Pages")
                mac.personPresses(KeyChord(.character("c"), .command))
                mac.personRests()
                write("@do menu \"Modifica > \(item)\"\n")
            })
            _ = try await kit.run("Fallo")
            let result = item == "Duplica" ? "Steps: all done." : "Steps: 1 failed (the clipboard is theirs"
            XCTAssertTrue(kit.model.messages[1].hasPrefix(result), "\(item): \(kit.model.messages[1])")
        }
        XCTAssertEqual(chosen.all, ["Duplica"])
    }

    // MARK: - What was opened

    private func browser() -> (mac: FakeMac, mail: MacNode, launcher: AppLauncher) {
        let mac = FakeMac(), mail = mac.addApp("Mail", "com.apple.mail", window: "Re: Rent")
        mac.add("AXButton", "Send", at: button, in: mail) { $0.act = { _ in } }
        mac.addApp("Safari", "com.apple.Safari", window: "News")
        return (mac, mail, mac.launcher(for: "Safari") { mac, window in mac.change(window) { $0.title = "Page" } })
    }

    /// The click on "Go ahead" is no sign that they have gone on with something else.
    func testAPageThatIsOpenedRightAfterAYesComesForward() async throws {
        let (mac, _, launcher) = browser()
        let kit = WholeTaskKit(mac, apps: launcher, model: ScriptedModel { _, message, write in
            write("@do click \(message.id(of: "button \"Send\"")) sends\n@do open \"https://example.com\"\n@do done \"It is open.\"\n")
        })
        kit.stage.onConfirm = { _ in
            mac.lock.withLock { (mac.touches.input, mac.touches.change) = (.now, .now) }
            return true
        }
        let outcome = try await kit.run("Send it and open the page")
        XCTAssertEqual(outcome, .done("It is open."))
        XCTAssertEqual(mac.frontName, "Safari")
    }

    /// Nor is the Return that has sent a typed question.
    func testAPageThatIsOpenedRightAfterATypedQuestionComesForward() async throws {
        let (mac, _, launcher) = browser()
        let kit = WholeTaskKit(mac, apps: launcher, model: ScriptedModel { _, _, write in
            try await Task.sleep(for: .milliseconds(300))
            write("@do open \"https://example.com\"\n@do done \"It is open.\"\n")
        })
        mac.personPresses(KeyChord(.named(.enter)))
        try await Task.sleep(for: .milliseconds(5))
        _ = try await kit.run("Open the page")
        XCTAssertEqual(mac.frontName, "Safari")
    }

    /// One click somewhere while Claude thinks. They wait for what they have asked for.
    func testWhatWasOnlyOpenedIsShownOnceTheirHandsRest() async throws {
        for isBusy in [false, true] {
            let mac = FakeMac(), mail = mac.addApp("Mail", "com.apple.mail", window: "Re: Rent")
            mac.addApp("Notes", "com.apple.Notes", window: "Groceries")
            let kit = WholeTaskKit(mac, model: ScriptedModel { _, _, write in
                mac.personClicks(mail)
                try await Task.sleep(for: .milliseconds(isBusy ? 200 : 1_200))
                write("Sure.\n@do open \"Notes\"\n@do done \"Notes is open.\"\n")
            })
            let outcome = try await kit.run("Open Notes")
            XCTAssertEqual(outcome, .done("Notes is open."))
            XCTAssertEqual(mac.frontName, isBusy ? "Mail" : "Notes")
            XCTAssertEqual(kit.stage.behind, isBusy ? ["Notes"] : [])
        }
    }

    /// A task that goes on in what it has opened is not about seeing it.
    func testWhatATaskHasWorkedInStaysBehind() async throws {
        let mac = FakeMac(), mail = mac.addApp("Mail", "com.apple.mail", window: "Re: Rent")
        let note = mac.add("AXTextArea", "Note", at: area, in: mac.addApp("Notes", "com.apple.Notes", window: "Groceries"))
        mac.putFocus(on: note)
        let kit = WholeTaskKit(mac, model: ScriptedModel { _, _, write in
            mac.personClicks(mail)
            try await Task.sleep(for: .milliseconds(1_200))
            write("Sure.\n@do open \"Notes\"\n@do type \"Milk\"\n@do done \"Milk is on the list.\"\n")
        })
        _ = try await kit.run("Put milk on the list")
        XCTAssertEqual(mac.value(note), "Milk")
        XCTAssertEqual([mac.frontName ?? "", "\(kit.stage.behind)"], ["Mail", "[]"])
    }
}
