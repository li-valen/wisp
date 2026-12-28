import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// Things of the person's that a task must not take while they go on working: the tab that they have gone to, what they have copied, and a yes that they have
/// given already.
@MainActor
final class WholeTaskOwnThingsTests: XCTestCase {
    private let area = CGRect(x: 100, y: 100, width: 800, height: 600), top = CGRect(x: 100, y: 20, width: 120, height: 24)
    private let mac = FakeMac(), copy = KeyChord(.character("c"), .command)

    private func text(_ name: String, in window: MacNode) -> MacNode {
        let node = mac.add("AXTextArea", name, at: area, in: window)
        mac.putFocus(on: node)
        return node
    }

    // MARK: - Another tab

    private struct Tabs { let window, trains, essay: MacNode }

    private func tabs() -> Tabs {
        let window = mac.addApp("Safari", "com.apple.Safari", window: "Trains")
        let trains = text("Trains", in: window), essay = mac.add("AXTextArea", "Essay", at: area, in: window)
        mac.add("AXRadioButton", "Trains", at: top, in: window) {
            $0.subrole = "AXTabButton"
            $0.act = { mac in mac.putFocus(on: trains); mac.change(window) { $0.title = "Trains" } }
        }
        return Tabs(window: window, trains: trains, essay: essay)
    }

    /// They ask about the trains, press cmd+2 and write their essay there.
    func testTheTabThatTheyHaveGoneToIsLeftAlone() async throws {
        let mac = mac, tabs = tabs()
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            switch turn {
            case 1:
                mac.personPresses(KeyChord(.character("2"), .command))
                mac.putFocus(on: tabs.essay)
                mac.change(tabs.window) { $0.title = "(1) Essay" }
                mac.personTypes("One ")
                write("@do type \(message.id(of: "area \"Trains\"")) \"Lisbon\"\n")
            case 2: write("@do click \(message.id(of: "tab \"Trains\""))\n")
            case 3: write("@do key cmd+1\n")
            default: write("Your essay is in front now. I leave it alone.")
            }
        })
        _ = try await kit.run("Look up the trains to Lisbon")
        mac.personTypes("two")
        XCTAssertEqual([mac.value(tabs.essay), mac.value(tabs.trains)], ["One two", ""])
        for message in kit.model.messages.dropFirst() { XCTAssertTrue(message.contains("They have gone to another tab"), message) }
        for message in kit.model.messages.dropFirst(2) { XCTAssertTrue(message.hasPrefix("Steps: 1 failed (that would change the tab they work in"), message) }
        XCTAssertEqual(kit.model.messages.count, 4)
    }

    /// The page has another title because of the step, or by itself. That is nobody's tab but the task's.
    func testATitleThatChangesIsNoOtherTab() async throws {
        let mac = mac, tabs = tabs()
        mac.add("AXButton", "Search", at: CGRect(x: 300, y: 20, width: 120, height: 24), in: tabs.window) { $0.act = { mac in mac.change(tabs.window) { $0.title = "Trains to Lisbon" } } }
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            switch turn {
            case 1: write("@do click \(message.id(of: "button \"Search\""))\n")
            case 2:
                mac.change(tabs.window) { $0.title = "News" }
                write("@do scroll down 1\n")
            case 3:
                // They have typed in it, and the app says so.
                mac.personTypes("x")
                mac.personPresses(KeyChord(.character("s"), .command))
                mac.change(tabs.window) { $0.title = "News — Edited" }
                write("@do scroll down 1\n")
            case 4: write("@do click \(message.id(of: "tab \"Trains\""))\n@do done \"There.\"\n")
            default: XCTFail("turn \(turn)")
            }
        })
        let outcome = try await kit.run("Look up the trains to Lisbon")
        XCTAssertEqual(outcome, .done("There."))
        XCTAssertFalse(kit.model.messages.contains { $0.contains("another tab") })
    }

    /// They only had a look there, and are back.
    func testOnceTheyAreBackTheTabIsWispsToUse() async throws {
        let mac = mac, tabs = tabs()
        let goes = { @Sendable (title: String) in
            mac.personPresses(KeyChord(.character("2"), .command))
            mac.change(tabs.window) { $0.title = title }
            mac.personRests()
        }
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            if turn == 1 { goes("Essay") } else if turn == 2 { goes("Trains") }
            write(turn < 4 ? "@do click \(message.id(of: "tab \"Trains\""))\n" : "Hm.")
        })
        _ = try await kit.run("Look up the trains to Lisbon")
        XCTAssertTrue(kit.model.messages[1].contains("another tab"), kit.model.messages[1])
        XCTAssertFalse(kit.model.messages[2].contains("another tab"), kit.model.messages[2])
        XCTAssertTrue(kit.model.messages[3].hasPrefix("Steps: all done."), kit.model.messages[3])
    }

    // MARK: - What they have copied

    private func copies(mayCopy: Bool, goesOn: Bool) async throws -> WholeTaskKit {
        _ = text("Note", in: mac.addApp("Notes", "com.apple.Notes", window: "Groceries"))
        _ = text("Essay", in: mac.addApp("Pages", "com.apple.iWork.Pages", window: "Essay"))
        mac.copies = 5
        let mac = mac, kit = WholeTaskKit(mac, model: ScriptedModel { turn, _, write in
            if goesOn, turn == 1 {
                mac.personGoes(to: "Pages")
                mac.personTypes("As he says, ")
                mac.personRests()
            }
            write(turn == 1 ? "@do key cmd+c\n@do done \"Copied.\"\n" : "Hm.")
        })
        kit.loop.settings.mayCopy = mayCopy
        _ = try await kit.run("Move that to the other list")
        return kit
    }

    /// A quote for the essay is on it, and they are about to paste that.
    func testTheirClipboardIsNotReplacedWhileTheyWrite() async throws {
        let kit = try await copies(mayCopy: false, goesOn: true)
        XCTAssertEqual(mac.copies, 5)
        XCTAssertTrue(kit.model.messages[1].hasPrefix("Steps: 1 failed (the clipboard is theirs"), kit.model.messages[1])
        XCTAssertEqual(kit.stage.replacedClipboards, 0)
    }

    func testWhoeverAsksForACopyGetsOne() async throws {
        let kit = try await copies(mayCopy: true, goesOn: true)
        XCTAssertEqual(mac.copies, 6)
        XCTAssertEqual(kit.stage.replacedClipboards, 0, "They know")
    }

    func testSomebodyWhoWatchesIsToldThatItIsGone() async throws {
        let kit = try await copies(mayCopy: false, goesOn: false)
        XCTAssertEqual(mac.copies, 6)
        XCTAssertEqual(kit.stage.replacedClipboards, 1)
    }

    // MARK: - A yes

    private func sends(changing changesButton: Bool) async throws -> (asked: Int, sent: Int) {
        let mac = mac, asked = CallNotes(), sent = CallNotes(), frame = CGRect(x: 0, y: 80, width: 1200, height: 800)
        let mail = mac.addApp("Chrome", "com.google.Chrome", window: "Gmail", isChromium: true), page = mac.add("AXWebArea", at: frame, in: mail)
        let button = mac.add("AXButton", "Send", at: CGRect(x: 100, y: 600, width: 100, height: 24), in: page) { $0.act = { _ in sent.all.append("sent") } }
        let essay = text("Essay", in: mac.add("AXWebArea", at: frame, in: mac.openWindow("Essay - Google Docs", in: "Chrome")))
        mac.bringUp(mail.id)
        let kit = WholeTaskKit(mac, limits: HandsLimits(patience: .milliseconds(900)), model: ScriptedModel { turn, message, write in
            if turn == 1 { mac.personClicks(essay) }
            if turn == 2 {
                // From now on they pause.
                DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { mac.personRests() }
                if changesButton {
                    mac.change(button) { $0.title = "Send all" }
                    return write("@do scroll down 1\n")
                }
            }
            write(turn < 4 ? "@do click \(message.id(of: "button \"Send")) sends\n@do done \"Sent.\"\n" : "I could not send it.")
        })
        kit.stage.onConfirm = { _ in asked.all.append("asked"); return true }
        let writer = Task {
            for _ in 0..<11 { mac.personTypes("x"); try await Task.sleep(for: .milliseconds(100)) }
        }
        _ = try await kit.run("Send it")
        try await writer.value
        return (asked.all.count, sent.all.count)
    }

    /// They have said yes and written on. The step could not be done in time, and Claude tries once more.
    func testAYesHoldsUntilTheStepIsDone() async throws {
        let end = try await sends(changing: false)
        XCTAssertEqual([end.asked, end.sent], [1, 1])
    }

    func testAYesIsForThatButtonAlone() async throws {
        let end = try await sends(changing: true)
        XCTAssertEqual(end.asked, 2)
    }
}
