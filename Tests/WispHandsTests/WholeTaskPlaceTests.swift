import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// Whole tasks in which text or a key would land in the wrong place: another app, a page that takes letters for shortcuts, or Wisp's own panel.
@MainActor
final class WholeTaskPlaceTests: XCTestCase {
    private let area = CGRect(x: 100, y: 100, width: 800, height: 600)

    // MARK: - Another app

    /// "Reply that I'm coming." Claude thinks, and the person goes to the terminal. The mail is written in Mail all the same.
    func testAMailIsNotTypedIntoTheTerminal() async throws {
        let mac = FakeMac()
        let run = CallNotes()
        let mail = mac.addApp("Mail", "com.apple.mail", window: "Inbox")
        let body = mac.add("AXTextArea", "Message", at: area, in: mail)
        mac.add("AXButton", "Reply", at: CGRect(x: 100, y: 20, width: 80, height: 24), in: mail) { $0.act = { $0.putFocus(on: body) } }
        let shell = mac.addApp("Terminal", "com.apple.Terminal", window: "zsh")
        let prompt = mac.add("AXTextArea", at: area, in: shell)
        mac.reacts { mac in if mac.value(prompt).contains("\n") { run.all.append(mac.value(prompt)) } }
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            guard turn == 1 else { return write("It is written.") }
            mac.personGoes(to: "Terminal")
            mac.putFocus(on: prompt)
            write("@do click \(message.id(of: "button \"Reply\""))\n@do type \"Hi Anna,\\nI'm coming.\\n\"\n@do done \"Sent.\"\n")
        })
        let outcome = try await kit.run("Reply that I'm coming")
        XCTAssertEqual(outcome, .done("Sent."))
        XCTAssertEqual(mac.value(body), "Hi Anna,\nI'm coming.\n")
        XCTAssertEqual(mac.value(prompt), "")
        XCTAssertEqual(run.all, [])
        XCTAssertEqual(mac.frontName, "Terminal")
    }

    // MARK: - Letters as shortcuts

    /// The box around a mail has the focus, and in it "e" archives and "#" deletes. The field comes 200 ms after the click.
    func testTextWaitsForTheFieldAndNotForAnyBox() async throws {
        let mac = FakeMac()
        let page = mac.add("AXWebArea", at: CGRect(x: 0, y: 80, width: 1200, height: 800),
                           in: mac.addApp("Google Chrome", "com.google.Chrome", window: "Inbox"))
        let box = mac.add("AXGroup", at: area, in: page)
        let field = mac.add("AXTextArea", at: nil, in: page)
        mac.add("AXButton", "Reply", at: CGRect(x: 100, y: 750, width: 80, height: 24), in: page) {
            $0.act = { mac in
                mac.putFocus(on: box)
                DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) {
                    mac.change(field) { $0.frame = CGRect(x: 100, y: 200, width: 800, height: 400) }
                    mac.putFocus(on: field)
                }
            }
        }
        let kit = WholeTaskKit(mac, model: ScriptedModel { _, message, write in
            write("@do click \(message.id(of: "button \"Reply\""))\n@do type \"See you there #\"\n@do done \"Written.\"\n")
        })
        let outcome = try await kit.run("Reply that I'm coming")
        XCTAssertEqual(outcome, .done("Written."))
        XCTAssertEqual(mac.value(box), "")
        XCTAssertEqual(mac.value(field), "See you there #")
    }

    /// Without a field nothing is typed. A box that can be edited is one, and so is whatever has the focus in an app without pages.
    func testWhatTakesTextWithoutBeingAField() async throws {
        func typed(in role: String, isEditable: Bool, onPage: Bool) async throws -> String {
            let mac = FakeMac()
            let window = mac.addApp("App", "com.example.app", window: "App")
            let holder = onPage ? mac.add("AXWebArea", at: area, in: window) : window
            let box = mac.add(role, at: area, in: holder) { $0.isEditable = isEditable }
            mac.putFocus(on: box)
            let kit = WholeTaskKit(mac, model: ScriptedModel { turn, _, write in write(turn == 1 ? "@do type \"Hello\"\n" : "I see.") })
            _ = try await kit.run("Type it")
            return mac.value(box)
        }
        let plain = try await typed(in: "AXGroup", isEditable: false, onPage: true)
        XCTAssertEqual(plain, "")
        let editable = try await typed(in: "AXGroup", isEditable: true, onPage: true)
        XCTAssertEqual(editable, "Hello")
        let native = try await typed(in: "AXTable", isEditable: false, onPage: false)
        XCTAssertEqual(native, "Hello", "in a table typing begins to edit")
    }

    /// In the middle of a long text the list of mails takes the focus. The rest must not be typed at it.
    func testALongTextEndsWhereTheListTakesTheFocus() async throws {
        let mac = FakeMac()
        let page = mac.add("AXWebArea", at: CGRect(x: 0, y: 80, width: 1200, height: 800),
                           in: mac.addApp("Google Chrome", "com.google.Chrome", window: "Inbox"))
        let row = mac.add("AXRow", "Rent", at: CGRect(x: 100, y: 740, width: 800, height: 24), in: page)
        let field = mac.add("AXTextArea", at: area, in: page)
        mac.putFocus(on: field)
        mac.reacts { mac in if mac.value(field).count == 200 { mac.putFocus(on: row) } }
        let text = String(repeating: "0123456789", count: 50)
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, _, write in write(turn == 1 ? "@do type \"\(text)\"\n" : "I see.") })
        _ = try await kit.run("Type it")
        XCTAssertEqual(mac.value(field).count, 200)
        XCTAssertEqual(mac.value(row), "")
        XCTAssertTrue(kit.model.messages[1].hasPrefix("Steps: 1 failed (the focus went elsewhere, typed only in part)."), kit.model.messages[1])
    }

    // MARK: - Wisp's own panel

    /// Somebody has opened the panel while Wisp asked. Mail is still in front, and keys to the screen would go to the panel. What is sent to Mail
    /// arrives there, and a shortcut has to wait.
    func testNothingIsPressedOrTypedIntoWispsOwnPanel() async throws {
        for (step, arrives) in [("key cmd+shift+d", false), ("key return", true), ("type \"Hi\"", true)] {
            let mac = FakeMac()
            let mail = mac.addApp("Mail", "com.apple.mail", window: "New Message")
            let body = mac.add("AXTextArea", "Message", at: area, in: mail)
            mac.putFocus(on: body)
            let kit = WholeTaskKit(mac, model: ScriptedModel { turn, _, write in
                guard turn == 1 else { return write("The panel is open.") }
                mac.openOwnPanel(true)
                write("@do \(step)\n@do done \"Sent.\"\n")
            })
            kit.stage.onConfirm = { _ in true }
            let outcome = try await kit.run("Send it")
            XCTAssertEqual(outcome, arrives ? .done("Sent.") : .answered, step)
            XCTAssertEqual(mac.postedToScreen, [], step)
            XCTAssertEqual(mac.value(body), step == "key return" ? "\n" : arrives ? "Hi" : "", step)
        }
    }

    /// "Send it", typed in the panel, which closes with the first step. Until the keyboard is back nobody can tell what has the focus, and a
    /// Return that seems to do nothing would go out into the chat a moment later.
    func testAReturnIsJudgedOnceTheAppHasTheKeyboardAgain() async throws {
        let mac = FakeMac()
        let page = mac.add("AXWebArea", at: CGRect(x: 0, y: 80, width: 1200, height: 800),
                           in: mac.addApp("Google Chrome", "com.google.Chrome", window: "Contact us - Google Chrome"))
        let box = mac.add("AXTextArea", "Type a message", at: area, in: page)
        mac.putFocus(on: box)
        let kit = WholeTaskKit(mac, model: ScriptedModel { _, _, write in
            mac.openOwnPanel(true)
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.06) { mac.openOwnPanel(false) }
            write("@do key return\n@do done \"Sent.\"\n")
        })
        var asked: [Risk?] = []
        kit.stage.onConfirm = { asked.append($0.risk); return true }
        let outcome = try await kit.run("Send it")
        XCTAssertEqual(outcome, .done("Sent."))
        XCTAssertEqual(asked, [.send])
        XCTAssertEqual(mac.value(box), "\n")
    }

    /// The question before a risky step gives the keyboard back a moment after the answer.
    func testAKeyWaitsUntilTheAppHasTheKeyboardAgain() async throws {
        let mac = FakeMac()
        let mail = mac.addApp("Mail", "com.apple.mail", window: "New Message")
        mac.putFocus(on: mac.add("AXTextArea", "Message", at: area, in: mail))
        let kit = WholeTaskKit(mac, model: ScriptedModel { _, _, write in
            mac.openOwnPanel(true)
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.08) { mac.openOwnPanel(false) }
            write("@do key cmd+s\n@do done \"Saved.\"\n")
        })
        let outcome = try await kit.run("Save it")
        XCTAssertEqual(outcome, .done("Saved."))
    }

    // MARK: - Pixels

    /// Mail has come up over the game: the click is still for the game.
    func testAPixelIsForTheWindowInThePictureWhateverLiesOverIt() async throws {
        let mac = FakeMac(), clicks = CallNotes()
        let game = mac.addApp("Game", "com.example.game", window: "Game")
        let place = CGRect(x: 600, y: 300, width: 100, height: 30)
        mac.add("AXGroup", at: place, in: game) { $0.act = { _ in clicks.all.append("played") } }
        mac.add("AXButton", "Archive", at: place, in: mac.addApp("Mail", "com.apple.mail", window: "Inbox")) {
            $0.act = { _ in clicks.all.append("archived") }
        }
        let kit = WholeTaskKit(mac, model: ScriptedModel { _, _, write in
            mac.personGoes(to: "Mail")
            write("@do click 640 312 safe\n@do done \"It runs.\"\n")
        })
        let outcome = try await kit.run("Press Play")
        XCTAssertEqual(outcome, .done("It runs."))
        XCTAssertEqual(clicks.all, ["played"])
        XCTAssertEqual(mac.frontName, "Mail")
    }

    func testAPixelIsNotClickedInAWindowThatWasMoved() async throws {
        let mac = FakeMac(), game = mac.addApp("Game", "com.example.game", window: "Game")
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, _, write in
            guard turn == 1 else { return write("It is not there any more.") }
            mac.change(game) { $0.frame = $0.frame?.offsetBy(dx: 50, dy: 0) }
            write("@do click 640 312\n@do done \"It runs.\"\n")
        })
        let outcome = try await kit.run("Press Play")
        XCTAssertEqual(outcome, .answered)
        XCTAssertEqual(mac.posted, [])
    }
}
