import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// Whole tasks in one reply, through windows that Claude had not seen when it wrote it.
@MainActor
final class WholeTaskNamesTests: XCTestCase {
    private nonisolated static let row = CGRect(x: 20, y: 100, width: 200, height: 28), button = CGRect(x: 400, y: 100, width: 120, height: 28)
    private let mac = FakeMac(), pressed = CallNotes()

    /// System Settings as it is when it has just opened. The page behind a row needs a moment.
    private func settings(pageAfter wait: Double = 0.15, _ page: @escaping @Sendable (FakeMac, MacNode) -> Void) {
        mac.addApp("Safari", "com.apple.Safari", window: "News")
        let window = mac.addApp("System Settings", "com.apple.systempreferences", window: "Wi-Fi")
        for (index, name) in ["Wi-Fi", "Appearance", "Sound"].enumerated() {
            mac.add("AXButton", name, at: Self.row.offsetBy(dx: 0, dy: Double(index) * 30), in: window) { [pressed] in
                $0.act = { mac in
                    pressed.all.append(name)
                    guard name == "Appearance" else { return }
                    DispatchQueue.global().asyncAfter(deadline: .now() + wait) { page(mac, window) }
                }
            }
        }
    }

    private func adding(_ name: String, at place: Int = 0, isEnabled: Bool = true) -> @Sendable (FakeMac, MacNode) -> Void {
        { [pressed] mac, window in
            let node = mac.add("AXButton", name, at: Self.button.offsetBy(dx: 0, dy: Double(place) * 40), in: window) {
                $0.act = { _ in pressed.all.append(name) }
                $0.isEnabled = isEnabled
            }
            mac.change(node) { _ in }
        }
    }

    private func kit(_ steps: String, then: String = "@do done \"I looked.\"\n") -> WholeTaskKit {
        WholeTaskKit(mac, model: ScriptedModel { turn, _, write in write(turn == 1 ? steps : then) })
    }

    private static let darkMode = """
    Switching to dark mode.
    @do open "System Settings"
    @do click "Appearance"
    @do click "Dark" safe
    @do done "Your Mac is dark now."\n
    """

    func testTheWholeWayIsOneReply() async throws {
        settings(adding("Dark"))
        let kit = kit(Self.darkMode)
        let outcome = try await kit.run("Switch to dark mode")
        XCTAssertEqual(outcome, .done("Your Mac is dark now."))
        XCTAssertEqual(pressed.all, ["Appearance", "Dark"])
        XCTAssertEqual(kit.model.messages.count, 1)
    }

    /// Two of them could be anything.
    func testANameThatIsThereTwiceIsNotPressed() async throws {
        let pages = [0, 1].map { adding("Dark", at: $0) }
        settings { mac, window in pages.forEach { $0(mac, window) } }
        let kit = kit(Self.darkMode)
        _ = try await kit.run("Switch to dark mode")
        XCTAssertEqual(pressed.all, ["Appearance"])
        XCTAssertTrue(kit.model.messages[1].hasPrefix("Steps: 1-2 done, 3 failed (\(HandsFailure.notThere.note)), 4 not run."), kit.model.messages[1])
    }

    func testANameThatNeverComesBringsANewLook() async throws {
        settings(adding("Dunkel"))
        let kit = kit(Self.darkMode), begin = ContinuousClock.now
        _ = try await kit.run("Switch to dark mode")
        XCTAssertEqual(pressed.all, ["Appearance"])
        XCTAssertEqual(kit.model.messages.count, 2)
        XCTAssertLessThan(begin.duration(to: .now), .seconds(4))
    }

    func testADimmedOneIsWaitedForUntilItLightsUp() async throws {
        let page = adding("Dark", isEnabled: false), button = Self.button
        settings { mac, window in
            page(mac, window)
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.4) {
                guard let dark = mac.lock.withLock({ mac.items.first { $0.value.title == "Dark" && $0.value.frame == button }?.key }) else { return }
                mac.change(MacNode(mac: mac, id: dark)) { $0.isEnabled = true }
            }
        }
        let outcome = try await kit(Self.darkMode).run("Switch to dark mode")
        XCTAssertEqual(outcome, .done("Your Mac is dark now."))
        XCTAssertEqual(pressed.all, ["Appearance", "Dark"])
    }

    /// Nothing is on its way before the first step, so nobody waits for a name that Claude has made up.
    func testAWrongNameInTheFirstStepCostsNoTime() async throws {
        settings { _, _ in }
        let kit = kit("@do click \"Subscribe\"\n"), begin = ContinuousClock.now
        _ = try await kit.run("Do it")
        XCTAssertLessThan(begin.duration(to: .now), .milliseconds(900))
        XCTAssertTrue(kit.model.messages[1].hasPrefix("Steps: 1 failed (\(HandsFailure.notThere.note))."), kit.model.messages[1])
    }

    /// "Search" is a field and the button beside it.
    func testATextGoesIntoTheFieldOfThatName() async throws {
        let window = mac.addApp("Music", "com.apple.Music", window: "Music")
        mac.add("AXButton", "Search", at: Self.button, in: window)
        let field = mac.add("AXTextField", "Search", at: Self.row, in: window) { $0.value = "" }
        let outcome = try await kit("@do type \"Search\" \"jazz\"\n@do done \"There.\"\n").run("Look for jazz")
        XCTAssertEqual(outcome, .done("There."))
        XCTAssertEqual(mac.value(field), "jazz")
    }

    // MARK: - Sending without having seen where

    /// The rows of a chat app. Its title says whose chat it is, unless `title` is always the same.
    private func chat(title: String? = nil) -> (box: MacNode, sent: CallNotes) {
        let window = mac.addApp("Messages", "com.apple.MobileSMS", window: "Leo"), sent = CallNotes()
        let box = mac.add("AXTextArea", "Message", at: CGRect(x: 300, y: 700, width: 800, height: 60), in: window) { $0.value = "" }
        let list = mac.add("AXTable", at: CGRect(x: 0, y: 40, width: 280, height: 800), in: window)
        for (index, name) in ["Leo, Friday", "Sofia, See you at seven"].enumerated() {
            mac.add("AXButton", name, at: CGRect(x: 0, y: 40 + Double(index) * 60, width: 280, height: 60), in: list) {
                $0.role = "AXLink"
                $0.act = { mac in
                    mac.change(window) { $0.title = title ?? String(name.prefix { $0 != "," }) }
                    mac.putFocus(on: box)
                }
            }
        }
        mac.reacts { mac in
            guard mac.value(box).hasSuffix("\n") else { return }
            sent.all.append(String(mac.value(box).dropLast()))
            mac.lock.withLock { mac.items[box.id]?.value = "" }
        }
        return (box, sent)
    }

    private func messageKit(_ target: String = "") -> WholeTaskKit {
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            guard turn == 1 else { return write("@do done \"I looked.\"\n") }
            write("@do click \(message.id(of: "link \"Sofia"))\n@do type \(target)\"Ten minutes late\\n\" sends\n@do done \"Sent.\"\n")
        })
        return kit
    }

    func testTheyAreAskedAboutAMessageAsEver() async throws {
        let (_, sent) = chat(), kit = messageKit("\"Message\" ")
        var windows: [String] = []
        kit.stage.onConfirm = { windows.append($0.window); return true }
        let outcome = try await kit.run("Tell Sofia I'm ten minutes late")
        XCTAssertEqual([windows, sent.all], [["Sofia"], ["Ten minutes late"]])
        XCTAssertEqual(outcome, .done("Sent."))
    }

    /// With the question turned off the title has to say that it is her chat, or Claude looks before anything is typed.
    func testWithoutAQuestionTheTitleHasToSayWhoseChatItIs() async throws {
        let (box, sent) = chat(title: "Messages"), kit = messageKit()
        kit.loop.settings = HandsSettings(askBeforeRisky: false)
        _ = try await kit.run("Tell Sofia I'm ten minutes late")
        XCTAssertEqual(sent.all, [])
        XCTAssertEqual(kit.model.messages.count, 2)
        XCTAssertEqual(mac.value(box), "")
    }

    func testWithoutAQuestionItGoesOutWhereTheTitleSaysSo() async throws {
        let (_, sent) = chat(), kit = messageKit()
        kit.loop.settings = HandsSettings(askBeforeRisky: false)
        _ = try await kit.run("Tell Sofia I'm ten minutes late")
        XCTAssertEqual(sent.all, ["Ten minutes late"])
        XCTAssertEqual(kit.model.messages.count, 1)
    }

    /// Nobody has seen the button that it presses.
    func testWithoutAQuestionNothingRiskyIsDoneByName() async throws {
        settings(adding("Delete All"))
        let kit = kit("@do open \"System Settings\"\n@do click \"Appearance\"\n@do click \"Delete All\" deletes\n@do done \"Gone.\"\n")
        kit.loop.settings = HandsSettings(askBeforeRisky: false)
        _ = try await kit.run("Delete all of them")
        XCTAssertEqual(pressed.all, ["Appearance"])
        XCTAssertEqual(kit.model.messages.count, 2)
    }
}
