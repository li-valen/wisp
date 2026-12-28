import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// Messages of several lines in chats, where Return sends.
@MainActor
final class WholeTaskChatTests: XCTestCase {
    private static let enter = KeyChord(.named(.enter))
    private static let draft = "Hi Anna,\n\nI can't make it on Friday.\nBest, V"

    private struct Chat {
        let mac = FakeMac(), sent = CallNotes()
        let box: MacNode

        /// Return sends what is in the box, and the other key begins a new line.
        init(_ name: String, _ id: String, window: String = "Anna", line: KeyModifiers = .shift) {
            let window = mac.addApp(name, id, window: window)
            box = mac.add("AXTextArea", "Message to Anna", at: CGRect(x: 100, y: 700, width: 900, height: 90), in: window)
            mac.putFocus(on: box)
            let (box, sent) = (box, sent)
            mac.apps[name]?.shortcuts[KeyChord(.named(.enter), line)] = { mac in
                let text = mac.value(box)
                mac.items[box.id]?.value = text + "\n"
            }
            mac.reacts { mac in
                guard mac.value(box).hasSuffix("\n") else { return }
                sent.all.append(String(mac.value(box).dropLast()))
                mac.lock.withLock { mac.items[box.id]?.value = "" }
            }
        }
    }

    private func kit(_ chat: Chat, asks: Bool, _ step: @escaping @Sendable (String) -> String) -> WholeTaskKit {
        let kit = WholeTaskKit(chat.mac, model: ScriptedModel { _, message, write in write("Sure.\n\(step(message))\n@do done \"There.\"\n") })
        kit.loop.settings = HandsSettings(askBeforeRisky: asks)
        return kit
    }

    private func written(_ text: String) -> String { "\"" + text.replacingOccurrences(of: "\n", with: "\\n") + "\"" }

    /// "Write a reply to Anna, but don't send it."
    func testADraftOfSeveralLinesStaysInTheBox() async throws {
        for asks in [true, false] {
            for hasTarget in [true, false] {
                let chat = Chat("Slack", "com.tinyspeck.slackmacgap"), text = written(Self.draft)
                let outcome = try await kit(chat, asks: asks) { "@do type \(hasTarget ? $0.id(of: "area") + " " : "")\(text)" }.run("Write a reply, but don't send it")
                XCTAssertEqual(outcome, .done("There."))
                XCTAssertEqual(chat.sent.all, [], "asks \(asks), target \(hasTarget)")
                XCTAssertEqual(chat.mac.value(chat.box), Self.draft)
            }
        }
    }

    /// One message with its lines, and one question for all of it.
    func testOnlyTheReturnAtTheEndSends() async throws {
        for asks in [true, false] {
            let chat = Chat("WhatsApp", "net.whatsapp.WhatsApp", window: "WhatsApp"), text = written(Self.draft + "\n")
            let kit = kit(chat, asks: asks) { "@do type \($0.id(of: "area")) \(text)" }
            var questions = 0
            kit.stage.onConfirm = { _ in
                questions += 1
                XCTAssertEqual(chat.sent.all, [])
                XCTAssertEqual(chat.mac.value(chat.box), Self.draft, "They can read what they would send")
                return true
            }
            _ = try await kit.run("Tell Anna")
            XCTAssertEqual(chat.sent.all, [Self.draft], "asks \(asks)")
            XCTAssertEqual(questions, asks ? 1 : 0)
        }
    }

    /// Apple's own app has another key for it.
    func testMessagesHasAKeyOfItsOwnForANewLine() async throws {
        let chat = Chat("Messages", "com.apple.MobileSMS", line: .option), text = written(Self.draft)
        _ = try await kit(chat, asks: false) { _ in "@do type \(text)" }.run("Write a reply, but don't send it")
        XCTAssertEqual(chat.mac.value(chat.box), Self.draft)
        _ = try await kit(chat, asks: false) { _ in "@do key shift+return 2\n@do type \"V\"" }.run("And my name")
        XCTAssertEqual(chat.mac.value(chat.box), Self.draft + "\n\nV")
        XCTAssertFalse(chat.mac.posted.contains(.keyDown(Self.enter)))
    }

    /// Nobody knows the key of every app, and an update can change it. Then one line has gone out, and no more.
    func testIfThatKeySendsAsWellNothingMoreGoesOut() async throws {
        let chat = Chat("Slack", "com.tinyspeck.slackmacgap"), text = written(Self.draft), (box, sent) = (chat.box, chat.sent)
        chat.mac.apps["Slack"]?.shortcuts[KeyChord(.named(.enter), .shift)] = { mac in
            sent.all.append(mac.value(box))
            mac.items[box.id]?.value = ""
        }
        let kit = WholeTaskKit(chat.mac, model: ScriptedModel { turn, _, write in write(turn == 1 ? "@do type \(text)\n@do done \"There.\"\n" : "One line went out by itself.") })
        kit.loop.settings = HandsSettings(askBeforeRisky: false)
        let outcome = try await kit.run("Write a reply, but don't send it")
        XCTAssertEqual(outcome, .answered)
        XCTAssertEqual(sent.all, ["Hi Anna,"])
        XCTAssertEqual(chat.mac.value(box), "")
        XCTAssertTrue(kit.model.messages.last?.contains(HandsFailure.sentTooEarly.note) == true)
    }

    /// The first Return takes over the name, and what comes behind it is the message.
    func testBehindTheNameOfSomebodyItIsAMessageAsWell() async throws {
        let chat = Chat("Messages", "com.apple.MobileSMS", line: .option), text = written("Anna\n" + Self.draft + "\n")
        let name = chat.mac.add("AXTextField", "To:", at: CGRect(x: 100, y: 60, width: 400, height: 24), in: MacNode(mac: chat.mac, id: chat.mac.root(of: chat.box.id)))
        chat.mac.putFocus(on: name)
        let box = chat.box
        chat.mac.apps["Messages"]?.shortcuts[Self.enter] = { $0.setFocus(to: box.id) }
        _ = try await kit(chat, asks: false) { _ in "@do type \(text)" }.run("Tell Anna")
        XCTAssertEqual(chat.mac.value(name), "Anna")
        XCTAssertEqual(chat.sent.all, [Self.draft])
    }

    // MARK: - While Claude is still thinking

    /// Nobody listens before the first step. They click on another chat or begin to write in the box, and go on to something else: one window has all the
    /// chats and one title for them, so Claude has to look before anything goes out.
    func testWhatTheyDidInTheChatBeforeTheFirstStepIsSeenFirst() async throws {
        for asks in [true, false] {
            for hasClicked in [true, false] {
                let chat = Chat("WhatsApp", "net.whatsapp.WhatsApp", window: "WhatsApp"), mac = chat.mac
                let window = MacNode(mac: mac, id: mac.root(of: chat.box.id)), boss = mac.add("AXRow", "Boss", at: CGRect(x: 10, y: 100, width: 80, height: 24), in: window)
                mac.add("AXTextArea", "Note", at: CGRect(x: 100, y: 100, width: 800, height: 500), in: mac.addApp("Notes", "com.apple.Notes", window: "Mine"))
                let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
                    guard turn == 1 else { return write("There is something else in it now.") }
                    if hasClicked { mac.personClicks(boss) } else { mac.personTypes("honestly I think") }
                    mac.personGoes(to: "Notes")
                    write("Sure.\n@do type \(message.id(of: "area")) \"I'm late\\n\"\n@do done \"I told Anna.\"\n")
                })
                kit.loop.settings = HandsSettings(askBeforeRisky: asks)
                let outcome = try await kit.run("Tell Anna I'm late")
                XCTAssertEqual(outcome, .answered)
                XCTAssertEqual(chat.sent.all, [], "asks \(asks), clicked \(hasClicked)")
                XCTAssertEqual(mac.value(chat.box), hasClicked ? "" : "honestly I think")
                XCTAssertEqual(kit.model.messages.count, 2)
                XCTAssertFalse(kit.stage.heard.contains("I told Anna."))
            }
        }
    }

    /// That costs one look and no more, although they go on writing in their own window all the time.
    func testItLooksOnceAndThenItIsSent() async throws {
        let chat = Chat("Slack", "com.tinyspeck.slackmacgap"), mac = chat.mac
        let note = mac.add("AXTextArea", "Note", at: CGRect(x: 100, y: 100, width: 800, height: 500), in: mac.addApp("Notes", "com.apple.Notes", window: "Mine"))
        mac.putFocus(on: note)
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            if turn == 1 { mac.personGoes(to: "Notes") }
            mac.personTypes("a ")
            write("Sure.\n@do type \(message.id(of: "area")) \"I'm late\\n\"\n@do done \"I told Anna.\"\n")
        })
        kit.loop.settings = HandsSettings(askBeforeRisky: false)
        let outcome = try await kit.run("Tell Anna I'm late")
        XCTAssertEqual(outcome, .done("I told Anna."))
        XCTAssertEqual(chat.sent.all, ["I'm late"])
        XCTAssertEqual(kit.model.messages.count, 2)
        XCTAssertEqual(mac.value(note), "a a ")
    }

    /// Everywhere else a new line is a Return, as ever.
    func testInANoteEveryLineIsAReturn() async throws {
        let mac = FakeMac(), note = mac.add("AXTextArea", "Note", at: CGRect(x: 100, y: 100, width: 800, height: 600), in: mac.addApp("Notes", "com.apple.Notes", window: "Milk"))
        mac.putFocus(on: note)
        let text = written(Self.draft), kit = WholeTaskKit(mac, model: ScriptedModel { _, _, write in write("@do type \(text)\n@do done \"There.\"\n") })
        _ = try await kit.run("Write that down")
        XCTAssertEqual(mac.value(note), Self.draft)
        XCTAssertEqual(mac.posted.filter { $0 == .keyDown(Self.enter) }.count, 3)
    }
}
