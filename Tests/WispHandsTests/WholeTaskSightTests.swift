import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// What Claude gets to see while the person has something else in front, when things are not as they should be: an app that hangs, somebody who leaves in
/// the middle of a look, a page that changes meanwhile. Nothing of what the person has on the screen may be in it.
@MainActor
final class WholeTaskSightTests: XCTestCase {
    private let area = CGRect(x: 100, y: 100, width: 800, height: 600)
    private let button = CGRect(x: 100, y: 20, width: 120, height: 24)

    /// Word with a button in front, and a private letter in Pages.
    private struct Desk {
        let mac = FakeMac()
        let word, letter: MacNode

        init(_ area: CGRect, _ button: CGRect) {
            word = mac.addApp("Word", "com.microsoft.Word", window: "Report")
            mac.add("AXButton", "Save", at: button, in: word) { $0.act = { _ in } }
            letter = mac.add("AXTextArea", "Letter", at: area, in: mac.addApp("Pages", "com.apple.iWork.Pages", window: "Private letter"))
            mac.putFocus(on: letter)
        }
    }

    // MARK: - An app that hangs behind

    /// Word is busy with saving, and they have gone on.
    func testAnAppThatHangsBehindShowsNothingOfTheScreen() async throws {
        let desk = Desk(area, button), mac = desk.mac
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            guard turn == 1 else { return write("It is saving.") }
            mac.personGoes(to: "Pages")
            mac.reacts { $0.quirks.hangsBehind = true }
            write("@do click \(message.id(of: "button \"Save\""))\n")
        })
        _ = try await kit.run("Save it")
        XCTAssertTrue(mac.quirks.hangsBehind)
        XCTAssertFalse(kit.model.pictures[1].contains("The only screen"), "\(kit.model.pictures)")
        XCTAssertFalse(kit.model.messages[1].contains("typed or clicked in your window"), kit.model.messages[1])
        XCTAssertFalse(kit.model.messages[1].contains("Letter"), kit.model.messages[1])
    }

    /// Whatever they do in Pages is none of its business.
    func testNobodyIsWaitedForWhoTypesElsewhereWhileTheAppHangs() async throws {
        let desk = Desk(area, button), mac = desk.mac
        let kit = WholeTaskKit(mac, limits: HandsLimits(patience: .seconds(3)), model: ScriptedModel { turn, message, write in
            guard turn == 1 else { return write("It is saving.") }
            mac.personGoes(to: "Pages")
            mac.reacts { mac in if mac.frontName == "Pages", mac.value(desk.letter).isEmpty { mac.quirks.hangsBehind = true } }
            write("@do click \(message.id(of: "button \"Save\""))\n")
        })
        let typing = Task {
            while !Task.isCancelled {
                if mac.quirks.hangsBehind { mac.personTypes("x") }
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            }
        }
        defer { typing.cancel() }
        let outcome = try await kit.run("Save it")
        XCTAssertEqual(outcome, .answered)
        XCTAssertEqual(kit.stage.waits, [])
    }

    /// The list of the second turn is missing, because the app was busy just then. A link brings up the browser all the same.
    func testALookWithoutAnAppDoesNotLoseTheTask() async throws {
        let mac = FakeMac(), mail = mac.addApp("Mail", "com.apple.mail", window: "Inbox")
        let link = mac.add("AXButton", "Open", at: button, in: mail) { $0.act = { $0.switchTo("Safari") } }
        mac.add("AXButton", "Mark", at: button.offsetBy(dx: 200, dy: 0), in: mail) { $0.act = { _ in } }
        mac.add("AXLink", "Weather", at: button, in: mac.addApp("Safari", "com.apple.Safari", window: "News"))
        let letter = mac.add("AXTextArea", "Letter", at: area, in: mac.addApp("Pages", "com.apple.iWork.Pages", window: "Letter"))
        mac.putFocus(on: letter)
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            switch turn {
            case 1:
                mac.personGoes(to: "Pages")
                try await Task.sleep(for: HandsTiming.before)
                mac.personTypes("Dear Ann")
                mac.reacts { $0.quirks.hangsBehind = true }
                write("@do click \(message.id(of: "button \"Mark\""))\n")
            case 2:
                mac.reacts { _ in }
                mac.quirks.hangsBehind = false
                write("@do click e\(link.id - mail.id)\n")
            default: write("It is about the weather.")
            }
        })
        _ = try await kit.run("Mark it, and open the link")
        XCTAssertTrue(kit.model.messages[2].contains("App: Safari"), kit.model.messages[2])
        XCTAssertEqual(mac.frontName, "Pages")
    }

    /// On a second display. The app is awake then, also with the switch "Watch the screen during tasks" off.
    func testAWindowOverWhichNothingLiesIsShownWithoutWakingIt() async throws {
        for isChromium in [false, true] {
            let mac = FakeMac(), chat = mac.addApp("Chat", "com.example.chat", window: "general", isChromium: isChromium)
            mac.add("AXButton", "Join", at: button, in: chat) { $0.act = { _ in } }
            let pages = mac.addApp("Pages", "com.apple.iWork.Pages", window: "Letter")
            mac.change(pages) { $0.frame = CGRect(x: 1300, y: 0, width: 300, height: 900) }
            mac.letsWake = false
            let kit = WholeTaskKit(mac, model: ScriptedModel { turn, _, write in
                guard turn == 1 else { return write("I see.") }
                mac.personGoes(to: "Pages")
                write("@do scroll down 1\n")
            })
            _ = try await kit.run("Look at it")
            XCTAssertEqual(kit.model.pictures.last, ["Window \(chat.id)"], "Chromium \(isChromium)")
            XCTAssertEqual(mac.awake, [])
            XCTAssertEqual(mac.scrolled, ["Chat": 100], "\(kit.model.messages.last ?? "")")
        }
    }

    // MARK: - In the middle of a look

    /// They press cmd+tab while the picture is taken, and the list is there already.
    func testAPictureOfWhatTheyHaveGoneToIsThrownAway() async throws {
        let desk = Desk(area, button), mac = desk.mac, lists = CallNotes()
        mac.onList = { _ in lists.all.append("list") }
        let camera = MacCamera(mac: mac) { mac in
            while mac.lock.withLock({ lists.all.count < 2 }) { usleep(1_000) }
            usleep(30_000)
            mac.personGoes(to: "Pages")
        }
        let kit = WholeTaskKit(mac, camera: camera, model: ScriptedModel { turn, message, write in
            write(turn == 1 ? "@do click \(message.id(of: "button \"Save\""))\n" : "It is saved.")
        })
        _ = try await kit.run("Save it")
        XCTAssertEqual(kit.model.pictures[1], ["Window \(desk.word.id)"])
        XCTAssertTrue(kit.model.messages[1].contains("App: Word"), kit.model.messages[1])
    }

    /// A click on a link in Chrome behind their window: title and controls change while the list is made twice.
    func testTitleAndControlsAreOfTheSamePage() async throws {
        let mac = FakeMac(), lists = CallNotes(), button = button
        let shop = mac.addApp("Chrome", "com.google.Chrome", window: "Cart", isChromium: true)
        mac.add("AXButton", "Go", at: button, in: shop) { $0.act = { _ in } }
        mac.addApp("Pages", "com.apple.iWork.Pages", window: "Letter")
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            switch turn {
            case 1:
                mac.personGoes(to: "Pages")
                mac.onList = { mac in
                    lists.all.append("list")
                    guard lists.all.count == 2 else { return }
                    mac.change(shop) { $0.title = "Checkout" }
                    mac.add("AXButton", "Pay now", at: button.offsetBy(dx: 200, dy: 0), in: shop)
                }
                write("@do scroll down 1\n")
            case 2: write("@do key down\n@do done \"Yes.\"\n")
            default: write("no")
            }
        })
        let outcome = try await kit.run("Go on")
        XCTAssertTrue(kit.model.messages[1].contains("window \"Checkout\""), kit.model.messages[1])
        XCTAssertTrue(kit.model.messages[1].contains("Pay now"), kit.model.messages[1])
        XCTAssertEqual(outcome, .done("Yes."))
    }

    // MARK: - Whose window it is

    /// Return is pressed in the chat, and what has the focus in another window of the browser says nothing about that.
    func testAReturnIsJudgedByTheFieldThatGetsIt() async throws {
        for isKey in [true, false] {
            for theirs in [nil, "Safari", "Pages"] {
                let result = try await pressesReturn(isKey: isKey, theirs: theirs)
                let what = "key \(isKey), they are in \(theirs ?? "the chat"): \(result.message.prefix(120))"
                if isKey, theirs == "Safari" {
                    // Their window keeps its keys, and nothing says where Return would go in the other one.
                    XCTAssertEqual([result.asked, result.sent], [[], []], what)
                    XCTAssertTrue(result.message.hasPrefix("Steps: 1 done, 2 failed (no text field had the focus"), what)
                } else {
                    XCTAssertEqual(result.asked, ["send"], what)
                    XCTAssertEqual(result.sent, ["Return in Support"], what)
                }
            }
        }
    }

    private func pressesReturn(isKey: Bool, theirs: String?) async throws -> (asked: [String], sent: [String], message: String) {
        let mac = FakeMac(), sent = CallNotes(), asked = CallNotes()
        let chat = mac.addApp("Safari", "com.apple.Safari", window: "Support", shortcuts: [
            KeyChord(.named(.enter)): { mac in sent.all.append("Return in \(mac.apps["Safari"]?.window.flatMap { mac.items[$0]?.title } ?? "")") },
        ])
        let message = mac.add("AXTextField", "Type a message", at: button, in: chat)
        let entry = mac.add("AXTextArea", "Entry", at: area, in: mac.openWindow("My diary", in: "Safari"))
        let letter = mac.add("AXTextArea", "Letter", at: area, in: mac.addApp("Pages", "com.apple.iWork.Pages", window: "Letter"))
        [entry, letter].forEach(mac.putFocus)
        mac.personClicks(chat)
        mac.putFocus(on: message)
        mac.personRests()
        let goes: @Sendable () -> Void = {
            guard let theirs else { return }
            mac.personClicks(entry)
            if theirs != "Safari" { mac.personGoes(to: theirs) }
            mac.personRests()
        }
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, text, write in
            // They were busy before the first step, so Claude looks once more.
            guard turn == 1 || text.hasPrefix("Steps: 1 not run") else { return write("Sent.") }
            let field = text.id(of: "field \"Type a message\"")
            guard isKey else {
                if turn == 1 { goes() }
                return write("@do type \(field) \"See you at 8\\n\"\n")
            }
            write("@do type \(field) \"See you at 8\"\n")
            try await Task.sleep(for: .milliseconds(400))
            goes()
            write("@do key enter\n")
        })
        kit.stage.onConfirm = { question in
            asked.all.append(question.risk.map { "\($0)" } ?? "")
            return true
        }
        _ = try await kit.run("Tell support see you at 8")
        XCTAssertEqual(mac.value(message), "See you at 8")
        XCTAssertEqual([mac.value(entry), mac.value(letter)], ["", ""])
        return (asked.all, sent.all, kit.model.messages.last ?? "")
    }
}
