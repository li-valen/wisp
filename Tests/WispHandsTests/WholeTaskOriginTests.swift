import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// Whole tasks in which something comes to the front: from a step, by itself, or because the person went there. What is typed next must not land in it
/// unseen, and Claude has to find out about it.
@MainActor
final class WholeTaskOriginTests: XCTestCase {
    private let area = CGRect(x: 100, y: 100, width: 800, height: 600)
    private let button = CGRect(x: 100, y: 20, width: 120, height: 24)

    /// Notes with a note in front, Pages with a letter, and Slack with a message that nobody has sent yet.
    private struct Desk {
        let mac = FakeMac()
        let notes, note, letter, message: MacNode

        init(_ area: CGRect, _ button: CGRect) {
            notes = mac.addApp("Notes", "com.apple.Notes", window: "Groceries")
            note = mac.add("AXTextArea", "Note", at: area, in: notes)
            mac.add("AXButton", "New", at: button, in: notes) { $0.act = { _ in } }
            letter = mac.add("AXTextArea", "Letter", at: area, in: mac.addApp("Pages", "com.apple.iWork.Pages", window: "Letter"))
            message = mac.add("AXTextArea", "Message", at: area, in: mac.addApp("Slack", "com.tinyspeck.slackmacgap", window: "general"))
            [note, letter, message].forEach(mac.putFocus)
        }
    }

    private static func app(in message: String?) -> String {
        message?.split(separator: "\n").first { $0.hasPrefix("App: ") }.map { String($0.dropFirst(5)) } ?? "none"
    }

    // MARK: - Another app while Claude still writes

    /// Nobody can say why it came up. Whatever it was, the text was written for the note.
    func testATextNeverGoesToAnAppThatHasComeUpUnseen() async throws {
        for (seconds, isSwipe) in [(0.7, false), (1.5, false), (1.5, true), (2.6, false)] {
            let desk = Desk(area, button), mac = desk.mac
            let kit = WholeTaskKit(mac, model: ScriptedModel { turn, _, write in
                guard turn == 1 else { return write("There.") }
                write("@do key cmd+down\n@do type \"Milk\"\n")
                try await Task.sleep(for: .seconds(seconds))
                if isSwipe { mac.personSwipes(to: "Pages") } else { mac.switchTo("Pages") }
                write("@do type \"Eggs\"\n@do done \"There.\"\n")
            })
            _ = try await kit.run("Add milk and eggs")
            XCTAssertEqual(mac.value(desk.letter), "", "after \(seconds) s, swipe \(isSwipe)")
            XCTAssertTrue(mac.value(desk.note).hasPrefix("Milk"), mac.value(desk.note))
            XCTAssertEqual([mac.frontName ?? "", "\(mac.gaveBack)"], ["Pages", "[]"])
        }
    }

    /// They are in Pages, and swipe on to Slack while Wisp works in Notes behind it.
    func testASwipeIsNotUndone() async throws {
        let desk = Desk(area, button), mac = desk.mac
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            guard turn == 1 else { return write("There.") }
            mac.personGoes(to: "Pages")
            // Or that would count as what has changed apps.
            try await Task.sleep(for: HandsTiming.before)
            write("@do click \(message.id(of: "button \"New\""))\n@do type \"Milk\"\n")
            try await Task.sleep(for: .milliseconds(900))
            mac.personSwipes(to: "Slack")
            write("@do type \"Eggs\"\n@do done \"There.\"\n")
        })
        _ = try await kit.run("Add milk and eggs")
        XCTAssertEqual([mac.value(desk.note), mac.value(desk.message)], ["MilkEggs", ""])
        XCTAssertEqual([mac.frontName ?? "", "\(mac.gaveBack)"], ["Slack", "[]"])
        XCTAssertEqual(Self.app(in: kit.model.messages.last), "Notes, window \"Groceries\"")
    }

    // MARK: - Something that takes longer than a look

    /// "Join" in Zoom. Nobody touches anything, and the meeting opens while Claude thinks about what it has seen.
    private func zoom(closes: Bool = false) -> FakeMac {
        let mac = FakeMac(), button = button
        let join = mac.addApp("Zoom", "us.zoom.xos", window: "Join")
        mac.add("AXButton", "Join", at: button, in: join) {
            $0.act = { mac in
                DispatchQueue.global().asyncAfter(deadline: .now() + 0.8) {
                    mac.add("AXButton", "Mute", at: button, in: mac.openWindow("Meeting", in: "Zoom"))
                    if closes { mac.closeWindow(join) }
                }
            }
        }
        mac.addApp("Notes", "com.apple.Notes", window: "Shopping")
        return mac
    }

    func testAWindowThatComesWhileClaudeThinksIsTheNextOne() async throws {
        for closes in [false, true] {
            let mac = zoom(closes: closes)
            let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
                if turn == 1 { return write("@do click \(message.id(of: "button \"Join\""))\n") }
                try await Task.sleep(for: .seconds(1))
                write(turn == 2 ? "@do wait 0\n" : "You are in.")
            })
            _ = try await kit.run("Join the meeting and mute me")
            let last = try XCTUnwrap(kit.model.messages.last)
            XCTAssertEqual(Self.app(in: last), "Zoom, window \"Meeting\"", "closes \(closes)")
            XCTAssertEqual(kit.model.pictures.last, ["The only screen"])
            for words in ["They are working", "perhaps by them"] { XCTAssertFalse(last.contains(words), "nobody has done anything: \(last)") }
        }
    }

    /// An installer that is done and quits, long after the click. Nobody has touched anything, and Claude must not hear that they did.
    func testNobodyIsSaidToHaveClosedAWindowThatClosesByItself() async throws {
        for isTheirs in [false, true] {
            let mac = FakeMac(), window = mac.addApp("Setup", "com.example.setup", window: "Installing")
            mac.addApp("Notes", "com.apple.Notes", window: "Shopping")
            mac.add("AXButton", "Install", at: button, in: window) {
                $0.act = { mac in
                    if isTheirs { mac.personPresses(KeyChord(.character("q"), .command)) }
                    DispatchQueue.global().asyncAfter(deadline: .now() + 2.4) { mac.quit("Setup", front: "Notes") }
                }
            }
            let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
                if turn == 1 { return write("@do click \(message.id(of: "button \"Install\""))\n@do wait 3\n") }
                write(message.contains("was closed") ? "It is there." : "@do wait 1\n")
            })
            _ = try await kit.run("Install it")
            let last = try XCTUnwrap(kit.model.messages.last)
            XCTAssertTrue(last.contains(isTheirs ? "Your window was closed, perhaps by them." : "Your window was closed. Open"), last)
        }
    }

    /// It has not seen that window, so what it wrote for the other one waits.
    func testATextForTheWindowBeforeIsNotTypedIntoTheNewOne() async throws {
        let mac = FakeMac(), area = area, button = button
        let list = mac.addApp("Notes", "com.apple.Notes", window: "All Notes")
        let search = mac.add("AXTextArea", "Search", at: area, in: list), new = CallNotes()
        mac.putFocus(on: search)
        mac.add("AXButton", "Remind", at: button, in: list) {
            $0.act = { mac in
                DispatchQueue.global().asyncAfter(deadline: .now() + 0.8) {
                    let window = mac.openWindow("Reminder", in: "Notes")
                    mac.putFocus(on: mac.add("AXTextArea", "Text", at: area, in: window))
                    new.all.append("there")
                }
            }
        }
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            if turn == 1 { return write("@do click \(message.id(of: "button \"Remind\""))\n") }
            guard turn == 2 else { return write("There it is.") }
            try await Task.sleep(for: .seconds(1))
            write("@do type \"Milk\"\n")
        })
        _ = try await kit.run("Remind me")
        XCTAssertEqual(new.all, ["there"])
        XCTAssertEqual(mac.focus(of: "Notes").map { mac.value(MacNode(mac: mac, id: $0)) }, "")
        XCTAssertEqual(kit.model.messages.count, 3)
        XCTAssertEqual(Self.app(in: kit.model.messages[2]), "Notes, window \"Reminder\"")
    }

    /// A link in Mail, and a browser that was not running.
    func testAnAppThatComesWhileClaudeThinksIsTheNextOne() async throws {
        let mac = FakeMac(), mail = mac.addApp("Mail", "com.apple.mail", window: "Inbox")
        mac.add("AXButton", "Open", at: button, in: mail) {
            $0.act = { mac in DispatchQueue.global().asyncAfter(deadline: .now() + 0.8) { mac.switchTo("Safari") } }
        }
        mac.add("AXLink", "Weather", at: button, in: mac.addApp("Safari", "com.apple.Safari", window: "News"))
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            if turn == 1 { return write("@do click \(message.id(of: "button"))\n") }
            try await Task.sleep(for: .seconds(1))
            write(turn == 2 ? "@do wait 0\n" : "It is about the weather.")
        })
        _ = try await kit.run("Open the link and read it to me")
        XCTAssertEqual(Self.app(in: kit.model.messages.last), "Safari, window \"News\"")
        XCTAssertEqual(mac.frontName, "Safari")
    }

    /// The window that has come up is no sign that they do something else.
    func testWhatIsOpenedAfterALateWindowStillComesForward() async throws {
        let mac = zoom()
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            if turn == 1 { return write("@do click \(message.id(of: "button \"Join\""))\n") }
            try await Task.sleep(for: .seconds(1))
            write("@do open \"Notes\"\n@do done \"Notes is open.\"\n")
        })
        let outcome = try await kit.run("Join the meeting and open my notes")
        XCTAssertEqual(outcome, .done("Notes is open."))
        XCTAssertEqual(mac.frontName, "Notes")
    }

    // MARK: - In the app that the person is using

    /// They write a mail, and the task presses "Reply" in another window of Mail.
    private func mail(replyAfter seconds: Double) -> (mac: FakeMac, inbox: MacNode, body: MacNode) {
        let mac = FakeMac(), area = area
        let inbox = mac.addApp("Mail", "com.apple.mail", window: "Inbox")
        mac.add("AXButton", "Reply", at: button, in: inbox) {
            $0.act = { mac in
                let open: @Sendable () -> Void = {
                    mac.putFocus(on: mac.add("AXTextArea", "Answer", at: area, in: mac.openWindow("Re: Offer", in: "Mail")))
                }
                if seconds == 0 { open() } else { DispatchQueue.global().asyncAfter(deadline: .now() + seconds, execute: open) }
            }
        }
        let body = mac.add("AXTextArea", "Message", at: area, in: mac.openWindow("New Message", in: "Mail"))
        mac.personClicks(inbox)
        mac.personRests()
        return (mac, inbox, body)
    }

    func testAWindowThatComesUpInTheirAppDoesNotKeepTheirKeys() async throws {
        for seconds in [0, 0.45] {
            let (mac, _, body) = mail(replyAfter: seconds)
            let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
                guard turn == 1 else {
                    mac.personTypes(" see you soon")
                    return write("There it is.")
                }
                mac.personClicks(body)
                mac.personTypes("Dear Ann,")
                write("@do click \(message.id(of: "button \"Reply\""))\n")
                try await Task.sleep(for: .seconds(seconds == 0 ? 0 : 2.6))
            })
            _ = try await kit.run("Reply to the offer")
            XCTAssertEqual(mac.value(body), "Dear Ann, see you soon", "after \(seconds) s")
            XCTAssertEqual(Self.app(in: kit.model.messages.last), "Mail, window \"Re: Offer\"", "the task goes on there")
        }
    }

    /// The task works in Notes by now, and the button is one of Mail's from the list.
    func testAButtonOfTheirAppDoesNotTakeTheirKeysWhileTheTaskIsElsewhere() async throws {
        let (mac, _, body) = mail(replyAfter: 0), text = mac.add("AXTextArea", "Note", at: area, in: mac.addApp("Notes", "com.apple.Notes", window: "Groceries"))
        mac.putFocus(on: text)
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            guard turn == 1 else { return write("There it is.") }
            mac.personClicks(body)
            mac.personTypes("Dear Ann,")
            write("@do open \"Notes\"\n@do type \"Offer\"\n@do click \(message.id(of: "button \"Reply\""))\n")
        })
        _ = try await kit.run("Note the offer and reply to it")
        mac.personTypes(" see you soon")
        XCTAssertEqual([mac.value(body), mac.value(text)], ["Dear Ann, see you soon", "Offer"])
        XCTAssertEqual(Self.app(in: kit.model.messages.last), "Mail, window \"Re: Offer\"", "the task goes on there")
    }

    /// They have gone to Pages and read what they wrote. Naming that app does not put the cursor anywhere.
    func testATextDoesNotGoToTheirCursorBecauseTheirAppWasNamed() async throws {
        let desk = Desk(area, button), mac = desk.mac
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            switch turn {
            case 1:
                mac.personClicks(desk.letter)
                mac.personTypes("Dear Ann, I wanted to")
                write("@do click \(message.id(of: "button \"New\""))\n")
            case 2:
                try await Task.sleep(for: .milliseconds(300))
                write("@do focus \"Pages\"\n@do type \"Milk and eggs\"\n@do done \"Written.\"\n")
            case 3: write("@do type \"Milk and eggs\"\n@do done \"Written.\"\n")
            default: write("That is where you are writing.")
            }
        })
        let outcome = try await kit.run("Write the list")
        XCTAssertEqual(outcome, .answered)
        XCTAssertEqual(mac.value(desk.letter), "Dear Ann, I wanted to")
        XCTAssertTrue(kit.model.messages[2].hasPrefix("Steps: 1 done, 2-3 not run.\n\nThey typed or clicked in your window"), kit.model.messages[2])
        XCTAssertTrue(kit.model.messages[3].hasPrefix("Steps: 1 failed (they moved the cursor"), kit.model.messages[3])
    }
}
