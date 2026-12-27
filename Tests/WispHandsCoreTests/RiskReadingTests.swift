import CoreGraphics
import XCTest
@testable import WispHandsCore

/// What the reader finds out for the question before a risky step, and what the loop makes of it over a whole task.
@MainActor
final class RiskReadingTests: XCTestCase {
    private let tree = FakeTree()
    private let kit = LoopKit()
    private let screens = [FakeTree.screen]

    private func place(_ y: Double, width: Double = 80) -> CGRect { CGRect(x: 10, y: y, width: width, height: 20) }
    private func click(_ number: Int) -> HandCommand { .click(.element(ElementID(number))) }
    private func key(_ text: String) -> HandCommand {
        guard let chord = KeyChord(parsing: text) else { preconditionFailure("no such key: \(text)") }
        return .key(chord)
    }

    /// A tree whose focus, front app and default button can change.
    private final class Desk: AccessDesktop, @unchecked Sendable {
        private let lock = NSLock()
        private var state: (app: FrontApp?, focus: TreeNode?, button: TreeNode?, owner: Int32)
        let window: TreeNode?
        private(set) var hasShownPage = false

        init(app: FrontApp, window: TreeNode?, focus: TreeNode? = nil, button: TreeNode? = nil) {
            (self.window, state) = (window, (app, focus, button, 1))
        }

        func change(app: FrontApp? = nil, focus: TreeNode? = nil, owner: Int32? = nil) {
            lock.withLock { state = (app ?? state.app, focus ?? state.focus, state.button, owner ?? state.owner) }
        }
        func frontApp() -> FrontApp? { lock.withLock { state.app } }
        func frontWindow() -> TreeNode? { window }
        func openMenus() -> [TreeNode] { [] }
        func menuBar() -> TreeNode? { nil }
        func focusedNode() -> TreeNode? { lock.withLock { state.focus } }
        func node(at point: CGPoint) -> TreeNode? { nil }
        func defaultButton() -> TreeNode? { lock.withLock { state.button } }
        func showPage() { lock.withLock { hasShownPage = true } }
        func windowOwners() -> WindowOwners? { lock.withLock { [owner = state.owner] in WindowOwners { _ in owner } } }
        var isTypingProtected: Bool { false }
    }

    private let shop = FrontApp(name: "Safari", bundleID: "com.apple.Safari", window: "Shop")
    private let shell = FrontApp(name: "Terminal", bundleID: "com.apple.Terminal", window: "zsh")

    // MARK: - Whose button it is

    /// A filled-in form lies behind another app. Its button is pressed all the same, and hands it in.
    func testAButtonBehindAnotherAppIsJudgedByItsOwn() async throws {
        let window = tree.window()
        tree.add("AXTextField", "Email", at: place(20), in: window) { $0.value = "ada@example.com" }
        tree.add("AXButton", "Sign up", at: place(60), in: window)
        let desk = Desk(app: shop, window: window)
        let reader = ElementReader(desktop: desk)
        let list = try await reader.read()
        XCTAssertTrue(list.hasPersonalDetails)
        desk.change(app: shell)
        let context = try await reader.aim(click(2), on: screens).context
        XCTAssertEqual(context.app?.name, "Safari")
        XCTAssertTrue(context.hasPersonalDetails)
        XCTAssertEqual(RiskJudge.risk(of: HandStep(click(2)), in: context, typed: ""), .submit)
    }

    // MARK: - The default button

    func testReturnReadsTheDefaultButtonAndItsDialog() async throws {
        let window = tree.window { $0.subrole = "AXDialog" }
        tree.add("AXStaticText", at: place(20), in: window) { $0.value = "Pay $49.00 now?" }
        let button = tree.add("AXButton", "OK", at: place(60), in: window)
        let reader = ElementReader(desktop: Desk(app: shop, window: window, button: button))
        let context = try await reader.aim(key("return"), on: screens).context
        XCTAssertEqual(context.defaultButton, "OK")
        XCTAssertEqual(RiskJudge.risk(of: HandStep(key("return")), in: context, typed: ""), .pay)
        let other = try await reader.aim(key("tab"), on: screens).context
        XCTAssertEqual(other.defaultButton, "", "only Return presses it, so nothing else asks for it")
    }

    // MARK: - Names

    func testABoxWithTheFocusIsCalledByItsText() async throws {
        let window = tree.window()
        let box = tree.add("AXGroup", at: place(20), in: window)
        tree.add("AXStaticText", at: place(20), in: box) { $0.value = "Pay now" }
        let reader = ElementReader(desktop: Desk(app: shop, window: window, focus: box))
        let context = try await reader.aim(key("return"), on: screens).context
        XCTAssertEqual(context.name, "Pay now")
        XCTAssertEqual(RiskJudge.risk(of: HandStep(key("return")), in: context, typed: ""), .pay)
    }

    /// An icon on a page, and no word about what it does. Claude sees it and has to say so. Nobody is asked anything.
    func testAnIconWithoutANameNeedsAWordFromClaude() async throws {
        let window = tree.window()
        tree.add("AXButton", at: place(20), in: window)
        let reader = ElementReader(desktop: Desk(app: shop, window: window))
        let brain = ScriptedBrain(["@do click e1\n", "@do click e1 safe\n@do done \"Open.\"\n"])
        let outcome = try await kit.loop(brain, listing: reader).run()
        XCTAssertEqual(outcome, .done("Open."))
        let turns = await brain.turns
        XCTAssertEqual(turns.last?.results.map(\.status), [.failed(.noName)])
        XCTAssertEqual([kit.performed.count, kit.stage.questions.count], [1, 0])

        let marked = LoopKit()
        _ = try await marked.loop(ScriptedBrain(["@do click e1 sends\n@do done \"Sent.\"\n"]), listing: reader).run()
        XCTAssertEqual([marked.performed.count, marked.stage.questions.count], [1, 1])

        let free = LoopKit()
        let off = HandsSettings(askBeforeRisky: false)
        _ = try await free.loop(ScriptedBrain(["@do click e1\n@do done \"Open.\"\n"]), listing: reader, settings: off).run()
        XCTAssertEqual(free.performed.count, 1, "with the question turned off nobody needs to know")
    }

    func testATaskAsksForThePageBeforeItsFirstStep() async throws {
        let desk = Desk(app: FrontApp(name: "Slack", bundleID: "com.tinyspeck.slackmacgap"), window: tree.window())
        let reader = ElementReader(desktop: desk)
        _ = try await kit.loop(ScriptedBrain(["The blue one."]), listing: reader).run()
        XCTAssertFalse(desk.hasShownPage, "a question leaves the app as it is")
        _ = try await kit.loop(ScriptedBrain(["@do key down\n@do done \"Yes.\"\n"]), listing: reader).run()
        XCTAssertTrue(desk.hasShownPage)
    }

    /// A call comes up over the place after the picture was taken.
    func testAPixelUnderANewWindowIsNotClicked() async throws {
        let desk = Desk(app: shop, window: tree.window())
        let brain = StreamingBrain(log: kit.log) { turn, write in
            guard turn.number == 1 else { return write("A call is in the way.") }
            desk.change(owner: 2)
            write("@do click 640 312\n")
        }
        _ = try await kit.loop(brain, listing: ElementReader(desktop: desk)).run()
        XCTAssertEqual(brain.turns.last?.results.map(\.status), [.failed(.gone)])
        XCTAssertEqual(kit.performed, [])
    }

    // MARK: - A form with several pages

    func testDetailsFromAnEarlierPageCountUntilTheyAreHandedIn() async throws {
        let window = tree.window()
        let email = tree.add("AXTextField", "Email", at: place(20), in: window)
        let button = tree.add("AXButton", "Next", at: place(60), in: window)
        let desk = Desk(app: shop, window: window, focus: email)
        let tree = tree
        let hands = ScriptedHands(log: kit.log) { command, _, _ in
            switch command {
            case .type: tree.change(email) { $0.value = "ada@example.com" }
            // The next page has only a summary.
            default: tree.change(email) { $0.error = .gone }; tree.change(button) { $0.title = "Submit application" }
            }
        }
        let brain = ScriptedBrain([
            "@do type e1 \"ada@example.com\"\n@do click e2\n", "@do click e2\n", "@do click e2\n@do done \"It is in.\"\n",
        ])
        let outcome = try await kit.loop(brain, listing: ElementReader(desktop: desk), hands: hands).run()
        XCTAssertEqual(outcome, .done("It is in."))
        XCTAssertEqual(kit.stage.questions.map(\.risk), [.submit], "once: after that nothing is left to hand in")
        XCTAssertEqual(kit.performed.count, 4)
    }

    // MARK: - The terminal

    private func terminal(_ text: String?) -> Desk {
        let window = tree.window()
        let area = tree.add("AXTextArea", at: place(20, width: 700), in: window) { $0.value = text }
        return Desk(app: shell, window: window, focus: area)
    }

    private func run(_ steps: String, in desk: Desk) async throws -> (questions: [Risk?], statuses: [StepResult.Status]) {
        let kit = LoopKit()
        let brain = ScriptedBrain([steps, "I see."])
        _ = try await kit.loop(brain, listing: ElementReader(desktop: desk)).run()
        let turns = await brain.turns
        return (kit.stage.questions.map(\.risk), turns.last?.results.map(\.status) ?? [])
    }

    func testACommandFromTheHistoryIsReadBeforeReturn() async throws {
        let dangerous = try await run("@do key up\n@do key return\n", in: terminal("a@mac ~ % rm -rf build"))
        XCTAssertEqual(dangerous.questions, [.delete])
        let harmless = try await run("@do key up\n@do key return\n", in: terminal("a@mac ~ % ls"))
        XCTAssertEqual(harmless.questions, [])
        XCTAssertEqual(harmless.statuses, [.ok, .ok])
        let completed = try await run("@do type \"mak\\t\\n\"\n", in: terminal("a@mac ~ % rm -rf build"))
        XCTAssertEqual(completed.questions, [.delete], "only the terminal knows what Tab has added")
    }

    /// A note that ends without a Return does not stand in front of the command: "donerm" is no "rm".
    func testWhatWasTypedElsewhereDoesNotHideACommand() async throws {
        let window = tree.window()
        let note = tree.add("AXTextArea", "Note", at: place(20), in: window)
        let line = tree.add("AXTextArea", at: place(60, width: 700), in: window) { $0.value = "a@mac ~ % " }
        let notes = FrontApp(name: "Notes", bundleID: "com.apple.Notes"), shell = shell
        let editor = FrontApp(name: "Code", bundleID: "com.microsoft.VSCode")
        // Another app, and another field of the same one.
        for (first, second) in [(notes, shell), (editor, editor)] {
            tree.change(line) { $0.title = second == editor ? "Terminal 1, zsh" : "" }
            for command in ["@do type \"rm -rf build\\n\"\n", "@do type \"rm -rf build\"\n@do key return\n", "@do type \"rm -rf \"\n@do type \"build\\n\"\n"] {
                let kit = LoopKit()
                let desk = Desk(app: first, window: window, focus: note)
                let hands = ScriptedHands(log: kit.log) { command, _, _ in
                    if case .key(KeyChord(.character("t"), .command), _) = command { desk.change(app: second, focus: line) }
                }
                let steps = "@do type \"cleanup done\"\n@do key cmd+t\n\(command)@do done \"Yes.\"\n"
                let outcome = try await kit.loop(ScriptedBrain([steps]), listing: ElementReader(desktop: desk), hands: hands).run()
                XCTAssertEqual(outcome, .done("Yes."))
                XCTAssertEqual(kit.stage.questions.map(\.risk), [.delete], "\(second.name): \(command)")
            }
        }
    }

    func testALineThatCannotBeReadIsNotEntered() async throws {
        let hidden = try await run("@do key up\n@do key return\n", in: terminal(nil))
        XCTAssertEqual(hidden.statuses, [.ok, .failed(.unknownLine)])
        let own = try await run("@do type \"ls\\n\"\n@do key return\n", in: terminal(nil))
        XCTAssertEqual(own.statuses, [.ok, .ok], "Wisp typed all of it")
        let safe = try await run("@do key down\n@do key return safe\n", in: terminal(nil))
        XCTAssertEqual(safe.statuses, [.ok, .ok], "a menu in the terminal")
    }

    // MARK: - Messages

    /// "Anna" takes over the name, and only the second Return sends. The question comes when the message is there.
    func testChoosingWhomToWriteToDoesNotAsk() async throws {
        let messages = FrontApp(name: "Messages", bundleID: "com.apple.MobileSMS")
        let window = tree.window()
        let to = tree.add("AXTextField", "To:", at: place(20), in: window)
        let message = tree.add("AXTextField", "iMessage", at: place(60), in: window)
        for steps in ["@do type \"Anna\\nI'm coming\\n\"\n", "@do type \"Anna\"\n@do key return\n@do type \"I'm coming\\n\"\n"] {
            let desk = Desk(app: messages, window: window, focus: to)
            let (kit, stage) = (LoopKit(), ScriptedStage())
            var typed: [String] = []
            let hands = ScriptedHands(log: kit.log) { command, _, _ in
                kit.log.add("typed \(command.typedText)")
                if command.pressesReturn { desk.change(focus: message) }
            }
            stage.onConfirm = { question in
                typed += [kit.log.all.filter { $0.hasPrefix("typed") }.joined(separator: "|")]
                return question.risk == .send
            }
            let outcome = try await kit.loop(
                ScriptedBrain([steps + "@do done \"Sent.\"\n"]), listing: ElementReader(desktop: desk), hands: hands, stage: stage
            ).run()
            XCTAssertEqual(outcome, .done("Sent."), steps)
            XCTAssertEqual(typed.count, 1, "one question for one message")
            XCTAssertEqual(typed.first?.hasSuffix("|typed I'm coming"), true, "\(steps): \(typed)")
        }
    }
}
