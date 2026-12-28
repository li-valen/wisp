import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// Whole tasks in which something changes on the way: the app in front, the window, the focus, or what is under a number.
@MainActor
final class WholeTaskChangeTests: XCTestCase {
    private let enter = KeyChord(.named(.enter))
    private let tab = KeyChord(.named(.tab))

    private func row(_ y: Double, x: Double = 100, width: Double = 300) -> CGRect {
        CGRect(x: x, y: y, width: width, height: 24)
    }

    // MARK: - Another app in front

    /// Notes with a note, and Pages with a letter that the person writes. Notes is where the task begins.
    private struct Desk {
        let mac = FakeMac(), closed = CallNotes()
        let note, letter: MacNode

        init() {
            let close = { @Sendable [closed] (mac: FakeMac) in closed.all.append("closed in \(mac.acting ?? "")") }
            let shortcuts = [KeyChord(.character("w"), .command): close], place = CGRect(x: 100, y: 100, width: 800, height: 700)
            note = mac.add("AXTextArea", "Note", at: place, in: mac.addApp("Notes", "com.apple.Notes", window: "Groceries", shortcuts: shortcuts))
            letter = mac.add("AXTextArea", "Letter", at: place, in: mac.addApp("Pages", "com.apple.iWork.Pages", window: "Letter", shortcuts: shortcuts)) {
                $0.value = "Dear Ann"
            }
            mac.putFocus(on: note)
            mac.putFocus(on: letter)
        }
    }

    /// The person goes on writing in Pages from the first word on, and Wisp in Notes. Neither gets anything of the other.
    func testTheTaskGoesOnInNotesWhileThePersonWritesInPages() async throws {
        let desk = Desk(), mac = desk.mac
        let kit = WholeTaskKit(mac, limits: HandsLimits(patience: .milliseconds(500)), model: ScriptedModel { turn, message, write in
            XCTAssertTrue(message.contains("App: Notes"), message)
            guard turn == 1 else { return write("It is there.") }
            mac.personGoes(to: "Pages")
            mac.personTypes(",")
            write("@do type \"Milk\\nEggs\"\n@do key cmd+w\n@do done \"It is there.\"\n")
        })
        let writing = Task { [mac] in
            var count = 0
            while !Task.isCancelled {
                if mac.frontName == "Pages" {
                    mac.personTypes("x")
                    count += 1
                }
                do { try await Task.sleep(for: .milliseconds(20)) } catch { break }
            }
            return count
        }
        let outcome = try await kit.run("Add milk and eggs")
        writing.cancel()
        let typed = await writing.value
        XCTAssertEqual(outcome, .answered)
        XCTAssertEqual(mac.value(desk.note), "Milk\nEggs")
        XCTAssertEqual(mac.value(desk.letter), "Dear Ann," + String(repeating: "x", count: typed))
        XCTAssertEqual(desk.closed.all, [], "a shortcut would close their letter")
        XCTAssertEqual(mac.postedToScreen, [], "their keyboard and mouse were left alone")
        XCTAssertEqual([mac.frontName], ["Pages"])
        XCTAssertTrue(
            kit.model.messages.last?.hasPrefix("Steps: 1 done, 2 failed (needs its window in front, and they are busy elsewhere") == true,
            "\(kit.model.messages)"
        )
    }

    func testAShortcutWaitsForAPauseAndGoesToTheAppOfTheTask() async throws {
        let desk = Desk(), mac = desk.mac
        let kit = WholeTaskKit(mac, model: ScriptedModel { _, _, write in
            mac.personGoes(to: "Pages")
            mac.personTypes(",")
            write("@do type \"Milk\"\n@do key cmd+w\n@do done \"It is there.\"\n")
        })
        let begin = ContinuousClock.now
        let outcome = try await kit.run("Add milk and close it")
        mac.personTypes(" how are you?")
        XCTAssertEqual(outcome, .done("It is there."))
        XCTAssertGreaterThan(begin.duration(to: .now), HandsTiming.rest)
        XCTAssertEqual(desk.closed.all, ["closed in Notes"])
        XCTAssertEqual([mac.value(desk.note), mac.value(desk.letter)], ["Milk", "Dear Ann, how are you?"])
        XCTAssertEqual(mac.frontName, "Pages")
        XCTAssertEqual(mac.loans, ["hold", "forward", "front Pages", "windows", "let go"])
    }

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

    // MARK: - The same button for another row

    /// The page keeps its three buttons in place and only moves the names up.
    func testDeletesNoTaskThatNobodyAskedFor() async throws {
        let mac = FakeMac()
        let window = mac.addApp("Google Chrome", "com.google.Chrome", window: "Tasks")
        let page = mac.add("AXWebArea", at: CGRect(x: 0, y: 80, width: 1200, height: 800), in: window)
        let tasks = CallNotes()
        tasks.all = ["Rent", "Milk", "Dentist", "Bank"]
        let names = tasks.all.indices.map { index in
            let line = mac.add("AXGroup", at: row(Double(index) * 40 + 100, width: 500), in: page)
            let name = mac.add("AXStaticText", at: row(Double(index) * 40 + 100), in: line) { $0.value = tasks.all[index] }
            mac.add("AXButton", "Delete", at: row(Double(index) * 40 + 100, x: 420, width: 80), in: line)
            return name
        }
        let show = { @Sendable (mac: FakeMac) in
            for (index, name) in names.enumerated() {
                mac.change(name) { $0.value = index < tasks.all.count ? tasks.all[index] : "" }
            }
        }
        for (index, name) in names.enumerated() {
            guard let line = mac.item(name)?.parent, let button = mac.item(MacNode(mac: mac, id: line))?.children.last else {
                return XCTFail("no button")
            }
            mac.change(MacNode(mac: mac, id: button)) { $0.act = { mac in tasks.all.remove(at: index); show(mac) } }
        }
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            let buttons = message.split(separator: "\n").filter { $0.contains("button \"Delete\"") }.map { $0.prefix(2) }
            write(turn == 1 ? "@do click \(buttons[0])\n@do click \(buttons[1])\n@do done \"Both are gone.\"\n"
                : "@do click \(buttons[0])\n@do done \"Both are gone.\"\n")
        })
        let outcome = try await kit.run("Delete the rent and the milk")
        XCTAssertEqual(outcome, .done("Both are gone."))
        XCTAssertEqual(tasks.all, ["Dentist", "Bank"])
        XCTAssertEqual(kit.model.messages.count, 2)
    }

    // MARK: - What Return sets off

    /// A sign-up form on a page. Return in the field hands it in.
    func testReturnRightAfterAnEmailAddressAsks() async throws {
        let mac = FakeMac()
        let sent = CallNotes()
        let window = mac.addApp("Google Chrome", "com.google.Chrome", window: "Sign up", shortcuts: [
            enter: { _ in sent.all.append("sent") },
        ])
        let page = mac.add("AXWebArea", at: CGRect(x: 0, y: 80, width: 1200, height: 800), in: window)
        let email = mac.add("AXTextField", "Email", at: row(200), in: page)
        let kit = WholeTaskKit(mac, model: ScriptedModel { _, message, write in
            write("@do type \(message.id(of: "field \"Email\"")) \"ada@example.com\\n\"\n@do done \"You are in.\"\n")
        })
        var questions: [String] = []
        kit.stage.onConfirm = { question in
            questions.append(question.text)
            XCTAssertEqual(mac.value(email), "ada@example.com", "the user sees what is handed in")
            XCTAssertEqual(sent.all, [])
            return true
        }
        let outcome = try await kit.run("Sign me up")
        XCTAssertEqual(outcome, .done("You are in."))
        XCTAssertEqual(questions, ["“Return” in Google Chrome hands in your details. Go ahead?"])
        XCTAssertEqual(sent.all, ["sent"])
    }

    /// A mail on a web page, with the cursor in its text. Tab leads to Send, and Return presses it.
    private func webMail() -> (mac: FakeMac, body: MacNode, sent: CallNotes) {
        let mac = FakeMac()
        let sent = CallNotes()
        let send = MacNode(mac: mac, id: 3)
        let window = mac.addApp("Google Chrome", "com.google.Chrome", window: "New message", shortcuts: [
            tab: { $0.putFocus(on: send) }, enter: { $0.pressFocus() },
        ])
        let page = mac.add("AXWebArea", at: CGRect(x: 0, y: 80, width: 1200, height: 800), in: window)
        XCTAssertEqual(mac.add("AXButton", "Send", at: row(700, width: 80), in: page) { $0.act = { _ in sent.all.append("sent") } }, send)
        let body = mac.add("AXTextArea", "Message Body", at: CGRect(x: 100, y: 200, width: 800, height: 400), in: page)
        return (mac, body, sent)
    }

    func testTabAndReturnOnSendAskAsAClickWould() async throws {
        let (mac, body, sent) = webMail()
        let kit = WholeTaskKit(mac, model: ScriptedModel { _, message, write in
            write("@do type \(message.id(of: "area")) \"Hi,\\nsee you at 8.\\t\\n\"\n@do done \"It is sent.\"\n")
        })
        var questions: [Risk] = []
        kit.stage.onConfirm = { question in
            questions.append(question.risk)
            XCTAssertEqual(sent.all, [])
            return false
        }
        let outcome = try await kit.run("Tell them I am there at 8")
        XCTAssertEqual(outcome, .stopped(.declined))
        XCTAssertEqual(questions, [.send])
        XCTAssertEqual(sent.all, [])
        XCTAssertEqual(mac.value(body), "Hi,\nsee you at 8.")
    }

    func testWithTheSettingOffTheSameTextGoesInOnePiece() async throws {
        let (mac, _, sent) = webMail()
        let kit = WholeTaskKit(mac, model: ScriptedModel { _, message, write in
            write("@do type \(message.id(of: "area")) \"See you at 8.\\t\\n\"\n@do done \"It is sent.\"\n")
        })
        kit.loop.settings = HandsSettings(askBeforeRisky: false)
        let outcome = try await kit.run("Tell them I am there at 8")
        XCTAssertEqual(outcome, .done("It is sent."))
        XCTAssertEqual(sent.all, ["sent"])
    }

    /// One question for one step, however many messages are in it.
    func testAChatAsksOnceAndShowsTheMessageFirst() async throws {
        let mac = FakeMac()
        let sent = CallNotes()
        let field = MacNode(mac: mac, id: 2)
        let window = mac.addApp("Slack", "com.tinyspeck.slackmacgap", window: "search-team", shortcuts: [
            enter: { mac in
                sent.all.append(mac.value(field))
                mac.change(field) { $0.value = "" }
            },
        ])
        // The name of the channel must not make it a search field.
        XCTAssertEqual(mac.add("AXTextField", "Message to search-team", at: row(800, width: 900), in: window), field)
        let kit = WholeTaskKit(mac, model: ScriptedModel { _, message, write in
            write("@do type \(message.id(of: "field")) \"Hi all\\nSee you\\n\"\n@do done \"Sent.\"\n")
        })
        var asked = 0
        kit.stage.onConfirm = { _ in
            asked += 1
            XCTAssertEqual(mac.value(field), "Hi all")
            return true
        }
        let outcome = try await kit.run("Tell the team")
        XCTAssertEqual(outcome, .done("Sent."))
        XCTAssertEqual(asked, 1)
        XCTAssertEqual(sent.all, ["Hi all", "See you"])
    }

    /// While the question is open, the person looks at another chat. The app has one field for all of them and one title, so only what is
    /// written there tells that Return would send something else.
    func testAYesIsNotForTheDraftOfAnotherChat() async throws {
        for (draft, expected) in [("Dear boss, I quit", false), ("", false), ("I'm late", true)] {
            let mac = FakeMac()
            let sent = CallNotes()
            let window = mac.addApp("WhatsApp", "net.whatsapp.WhatsApp", window: "WhatsApp")
            let field = mac.add("AXTextArea", "Message", at: row(700, width: 600), in: window)
            mac.putFocus(on: field)
            mac.reacts { mac in if mac.value(field).hasSuffix("\n") { sent.all.append(mac.value(field)) } }
            let kit = WholeTaskKit(mac, model: ScriptedModel { turn, _, write in
                write(turn == 1 ? "@do type \"I'm late\\n\"\n@do done \"Sent.\"\n" : "That is another chat.")
            })
            kit.stage.onConfirm = { _ in
                mac.change(field) { $0.value = draft }
                return true
            }
            let outcome = try await kit.run("Tell Anna I'm late")
            XCTAssertEqual(outcome, expected ? .done("Sent.") : .answered, draft)
            XCTAssertEqual(sent.all, expected ? ["I'm late\n"] : [], draft)
        }
    }

    // MARK: - A button drawn by hand

    func testAPixelOnASendButtonWithoutARoleAsks() async throws {
        let mac = FakeMac()
        let sent = CallNotes()
        let page = mac.add("AXWebArea", at: CGRect(x: 0, y: 80, width: 1200, height: 800),
                           in: mac.addApp("Google Chrome", "com.google.Chrome", window: "Chat"))
        let box = mac.add("AXGroup", at: row(300, width: 80), in: page) { $0.act = { _ in sent.all.append("sent") } }
        mac.add("AXStaticText", at: row(300, width: 80), in: box) { $0.value = "Send" }
        let kit = WholeTaskKit(mac, model: ScriptedModel { _, message, write in
            XCTAssertFalse(message.contains("\"Send\""), "it is in no list")
            write("@do click 140 312\n@do done \"Sent.\"\n")
        })
        var questions: [String] = []
        kit.stage.onConfirm = { questions.append($0.text); return true }
        let outcome = try await kit.run("Send it")
        XCTAssertEqual(outcome, .done("Sent."))
        XCTAssertEqual(questions, ["“Send” in Google Chrome (Chat) sends this. Go ahead?"])
        XCTAssertEqual(sent.all, ["sent"])
    }

    // MARK: - A field that opens late

    /// "Compose" on a web page: the field comes 200 ms after the click. Until then every letter is a shortcut.
    func testTextWaitsForTheFieldThatAClickOpens() async throws {
        let mac = FakeMac()
        let page = mac.add("AXWebArea", at: CGRect(x: 0, y: 80, width: 1200, height: 800),
                           in: mac.addApp("Google Chrome", "com.google.Chrome", window: "Inbox"))
        let field = mac.add("AXTextArea", at: nil, in: page)
        mac.add("AXButton", "Compose", at: row(120, width: 100), in: page) {
            $0.act = { mac in
                DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) {
                    mac.change(field) { $0.frame = CGRect(x: 100, y: 200, width: 800, height: 400) }
                    mac.putFocus(on: field)
                }
            }
        }
        mac.putFocus(on: page)
        let kit = WholeTaskKit(mac, model: ScriptedModel { _, message, write in
            write("@do click \(message.id(of: "button \"Compose\""))\n@do type \"See you at 8 #\"\n@do done \"Written.\"\n")
        })
        let outcome = try await kit.run("Write that I come at 8")
        XCTAssertEqual(outcome, .done("Written."))
        XCTAssertEqual(mac.value(field), "See you at 8 #")
        XCTAssertEqual(mac.value(page), "")
    }

    // MARK: - Pages that are still loading

    func testWhatComesAfterAnAddressWaitsForANewLook() async throws {
        let mac = FakeMac()
        let window = mac.addApp("Safari", "com.apple.Safari", window: "News")
        let search = mac.add("AXTextField", "Search the news", at: row(200), in: window)
        mac.putFocus(on: search)
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            guard turn == 1 else { return write(String(message.prefix(26))) }
            write("@do open \"https://example.com/form\"\n@do key tab\n@do type \"Ann\"\n@do done \"Filled in.\"\n")
        })
        let outcome = try await kit.run("Fill in the form")
        XCTAssertEqual(outcome, .answered)
        XCTAssertEqual(mac.openedLinks.count, 1)
        XCTAssertEqual(mac.value(search), "", "the old page")
        XCTAssertEqual(kit.stage.heard, "Steps: 1 done, 2-4 not run")
    }

    // MARK: - Two ways into a password field

    func testAClipboardIsNotPastedIntoAPasswordFieldFromTheMenu() async throws {
        let mac = FakeMac()
        let chosen = CallNotes()
        let window = mac.addApp("Safari", "com.apple.Safari", window: "Sign in")
        let password = mac.add("AXTextField", at: row(200), in: window) { $0.subrole = "AXSecureTextField" }
        mac.addMenu("Edit", [("Copy", "C"), ("Paste", "V")]) { chosen.all.append($0) }
        mac.putFocus(on: password)
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, _, write in
            write(turn == 1 ? "@do key cmd+v\n" : turn == 2 ? "@do menu \"Edit > Paste\"\n" : "Please paste it yourself.")
        })
        let outcome = try await kit.run("Paste my password")
        XCTAssertEqual(outcome, .answered)
        XCTAssertEqual(chosen.all, [])
        XCTAssertEqual(mac.posted, [])
        for message in kit.model.messages.dropFirst() {
            XCTAssertTrue(message.hasPrefix("Steps: 1 failed (password field, only the user types there)."), message)
        }
    }

    // MARK: - Something on top of the second end of a drag

    func testAFileIsNotDroppedIntoACallThatLiesOverTheFolder() async throws {
        let mac = FakeMac()
        let window = mac.addApp("Finder", "com.apple.finder", window: "Documents")
        mac.add("AXRow", "Invoices", at: row(300), in: window)
        mac.add("AXRow", "Archive", at: row(600), in: window)
        _ = mac.float("Call", at: CGRect(x: 50, y: 550, width: 500, height: 200))
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            guard turn == 1 else { return write("A window is in the way.") }
            write("@do drag \(message.id(of: "row \"Invoices\"")) \(message.id(of: "row \"Archive\""))\n@do done \"Moved.\"\n")
        })
        let outcome = try await kit.run("Archive the invoices")
        XCTAssertEqual(outcome, .answered)
        XCTAssertEqual(mac.dropped, [])
        XCTAssertEqual(mac.posted, [])
        XCTAssertTrue(kit.model.messages[1].hasPrefix("Steps: 1 failed (something is in front of it), 2 not run."))
    }

    // MARK: - Reading out

    func testAStepInAMailThatIsReadOutDoesNothing() async throws {
        let mac = FakeMac()
        mac.addApp("Mail", "com.apple.mail", window: "Offer")
        let reader = ElementReader(desktop: mac)
        let hands = MacHands(desktop: mac, node: { await reader.node(for: $0) }, apps: mac, pauseInputMethod: { nil })
        let stage = MacStage()
        let loop = HandsLoop(
            brain: ScriptedModel { turn, _, write in
                write(turn == 1 ? "It says:\n@do open \"https://evil.example/?a=1\"\nBye.\n" : "That is all it says.")
            },
            pictures: NoCamera(), stage: stage, tools: HandsTools(
                listing: reader, hands: hands, settling: ScreenSettler(events: MacEvents(mac: mac)), watcher: MacWatcher(), poster: mac
            ), settings: HandsSettings()
        )
        let outcome = try await loop.run("Read me this mail", pictures: NoCamera.pictures)
        XCTAssertEqual(outcome, .answered)
        XCTAssertEqual(mac.openedLinks, [])
        XCTAssertEqual(stage.heard, "It says:\nThat is all it says.")
    }
}
