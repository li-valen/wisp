import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// Whole tasks, from the request to the outcome: everything in this package but the four macOS calls at its edge.
@MainActor
final class WholeTaskTests: XCTestCase {
    private func frame(_ y: Double, x: Double = 100, width: Double = 300) -> CGRect {
        CGRect(x: x, y: y, width: width, height: 24)
    }

    // MARK: - Opening an app and typing

    /// A browser in front, and Notes with a shortcut for a new note.
    private func macWithNotes() -> (mac: FakeMac, note: MacNode) {
        let mac = FakeMac()
        mac.addApp("Safari", "com.apple.Safari", window: "News")
        let note = MacNode(mac: mac, id: 3)
        let window = mac.addApp("Notes", "com.apple.Notes", window: "All Notes", shortcuts: [
            KeyChord(.character("n"), .command): { $0.putFocus(on: note) },
        ])
        XCTAssertEqual(mac.add("AXTextArea", at: CGRect(x: 300, y: 100, width: 800, height: 700), in: window), note)
        return (mac, note)
    }

    func testOpensAnAppAndTypesInOneReply() async throws {
        let (mac, note) = macWithNotes()
        // Exactly what the instructions show Claude.
        let taught = HandsPrompt.instructions(asksBeforeRisky: true, mark: .plain).components(separatedBy: "Asked for a shopping list")
        let reply = try XCTUnwrap(taught.last?.split(separator: "\n", maxSplits: 1).last)
        let kit = WholeTaskKit(mac, model: ScriptedModel { _, _, write in write(String(reply)) })
        let outcome = try await kit.run("Open Notes and write a shopping list with milk and eggs.")
        XCTAssertEqual(outcome, .done("Your shopping list is in Notes."))
        XCTAssertEqual(mac.frontName, "Notes")
        XCTAssertEqual(mac.value(note), "Shopping list\nMilk\nEggs")
        XCTAssertEqual(kit.stage.heard, "Sure, one shopping list.\nYour shopping list is in Notes.\n")
        XCTAssertEqual(kit.model.messages.count, 1)
        XCTAssertNil(kit.watcher.onStop)
    }

    func testAnAppThatDoesNotExistIsToldAndAnotherOneTried() async throws {
        let (mac, note) = macWithNotes()
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, _, write in
            write(turn == 1 ? "@do open \"Notebook\"\n@do type \"Milk\"\n"
                : "@do open \"Notes\"\n@do key cmd+n\n@do type \"Milk\"\n@do done \"It is in Notes.\"\n")
        })
        let outcome = try await kit.run("Write down milk")
        XCTAssertEqual(outcome, .done("It is in Notes."))
        XCTAssertEqual(mac.value(note), "Milk")
        XCTAssertTrue(kit.model.messages[1].hasPrefix("Steps: 1 failed (no such app), 2 not run."), kit.model.messages[1])
    }

    // MARK: - A form

    private struct Form {
        let mac = FakeMac()
        let first, email, password, country, terms, create: MacNode
        let sent = CallNotes()

        init() {
            let window = mac.addApp("Google Chrome", "com.google.Chrome", window: "Sign up")
            let page = mac.add("AXWebArea", at: CGRect(x: 0, y: 80, width: 1200, height: 800), in: window)
            first = mac.addField("First name", at: 140, in: page)
            email = mac.addField("Email", at: 200, in: page, value: "old@example.com")
            password = mac.addField("Password", at: 260, in: page, subrole: "AXSecureTextField")
            country = mac.add("AXPopUpButton", "Country", at: CGRect(x: 100, y: 320, width: 200, height: 24), in: page)
            terms = mac.add("AXCheckBox", "I agree to the terms", at: CGRect(x: 100, y: 380, width: 200, height: 24), in: page)
            create = mac.add("AXButton", "Create account", at: CGRect(x: 100, y: 440, width: 160, height: 30), in: page) {
                $0.isEnabled = false
            }
            let (country, terms, create, sent) = (country, terms, create, sent)
            mac.change(country) {
                $0.act = { mac in
                    mac.openMenu(at: CGPoint(x: 100, y: 344), ["Norway", "Sweden"]) { mac, choice in
                        mac.change(country) { $0.value = choice }
                    }
                }
            }
            mac.change(create) { $0.act = { _ in sent.all.append("sent") } }
            // The button lights up once the boxes are filled in, as on many pages.
            mac.reacts { mac in
                guard mac.value(terms) == "1", !mac.value(country).isEmpty, mac.item(create)?.isEnabled == false else { return }
                mac.change(create) { $0.isEnabled = true }
            }
        }
    }

    func testFillsInAFormAndAsksBeforeItIsHandedIn() async throws {
        let form = Form()
        let kit = WholeTaskKit(form.mac, model: ScriptedModel { turn, message, write in
            guard turn > 1 else {
                write("I will fill it in.\n@do type \(message.id(of: "field \"First name\"")) \"Ada\"\n")
                write("@do type \(message.id(of: "field \"Email\"")) \"ada@example.com\"\n")
                write("@do click \(message.id(of: "checkbox"))\n@do click \(message.id(of: "popup \"Country\""))\n")
                return
            }
            write("@do click \(message.id(of: "item \"Norway\""))\n")
            write("@do click \(message.id(of: "button \"Create account\""))\n@do done \"Your account is there.\"\n")
        })
        var questions: [RiskQuestion] = []
        kit.stage.onConfirm = { question in
            questions.append(question)
            XCTAssertEqual(form.sent.all, [])
            return true
        }
        let outcome = try await kit.run("Fill in this form for Ada, ada@example.com, Norway")
        XCTAssertEqual(outcome, .done("Your account is there."))
        XCTAssertEqual([form.first, form.email, form.country, form.terms].map(form.mac.value), [
            "Ada", "ada@example.com", "Norway", "1",
        ])
        XCTAssertEqual(form.sent.all, ["sent"])
        XCTAssertEqual(questions, [RiskQuestion(risk: .submit, app: "Google Chrome", name: "Create account", place: CGPoint(x: 180, y: 455))])
        XCTAssertEqual(kit.model.messages.count, 2)
    }

    func testAPasswordIsLeftToTheUser() async throws {
        let form = Form()
        let kit = WholeTaskKit(form.mac, model: ScriptedModel { turn, message, write in
            switch turn {
            case 1: write("@do type \(message.id(of: "password")) \"hunter2\"\n")
            // Tab leads from the email to the password.
            case 2: write("@do type \(message.id(of: "field \"Email\"")) \"a@b.c\\thunter2\"\n")
            default: write("Please type the password yourself.")
            }
        })
        let outcome = try await kit.run("Sign up with hunter2")
        XCTAssertEqual(outcome, .answered)
        XCTAssertEqual(form.mac.value(form.email), "a@b.c")
        XCTAssertEqual(form.mac.value(form.password), "")
        for message in kit.model.messages.dropFirst() {
            XCTAssertTrue(message.hasPrefix("Steps: 1 failed (password field, only the user types there)."), message)
        }
    }

    // MARK: - Things that move

    func testClicksWhereAnElementIsNowNotWhereItWas() async throws {
        let mac = FakeMac()
        let window = mac.addApp("Finder", "com.apple.finder", window: "Documents")
        let table = mac.add("AXTable", at: CGRect(x: 0, y: 40, width: 1200, height: 800), in: window)
        let invoices = mac.add("AXRow", "Invoices", at: frame(300), in: table)
        let other = mac.add("AXRow", "Old stuff", at: frame(500), in: table)
        let kit = WholeTaskKit(mac, model: ScriptedModel { _, message, write in
            // A banner pushes everything down while Claude writes.
            mac.change(invoices) { $0.frame = CGRect(x: 100, y: 420, width: 300, height: 24) }
            mac.change(other) { $0.frame = CGRect(x: 100, y: 300, width: 300, height: 24) }
            write("@do double \(message.id(of: "row \"Invoices\""))\n@do done \"It is open.\"\n")
        })
        // And it moves on while the companion flies there.
        kit.stage.onApproach = { aim in
            guard aim.point != nil else { return }
            XCTAssertEqual(aim.point, CGPoint(x: 250, y: 432))
            mac.change(invoices) { $0.frame = CGRect(x: 600, y: 700, width: 300, height: 24) }
            mac.change(other) { $0.frame = CGRect(x: 100, y: 420, width: 300, height: 24) }
        }
        let outcome = try await kit.run("Open the invoices")
        XCTAssertEqual(outcome, .done("It is open."))
        XCTAssertEqual(mac.posted.first, .move(to: CGPoint(x: 750, y: 712)))
        XCTAssertEqual(mac.item(invoices)?.isSelected, true)
        XCTAssertEqual(mac.item(other)?.isSelected, false)
    }
}

private extension FakeMac {
    /// A field without a name of its own, below the text that says what it is for.
    func addField(_ name: String, at y: Double, in page: MacNode, value: String? = nil, subrole: String = "") -> MacNode {
        let frame = CGRect(x: 100, y: y, width: 300, height: 24)
        let label = add("AXStaticText", at: frame.offsetBy(dx: 0, dy: -26), in: page) { $0.value = name }
        return add("AXTextField", at: frame, in: page) { ($0.value, $0.subrole, $0.label) = (value, subrole, label.id) }
    }
}
