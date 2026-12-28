import CoreGraphics
import WispCore
import XCTest
@testable import WispHandsCore

/// How often a whole task asks, when, and what the question says.
@MainActor
final class AskLoopTests: XCTestCase {
    private let kit = LoopKit()
    private let mail = FrontApp(name: "Mail", bundleID: "com.apple.mail", window: "Inbox")

    /// Runs a task in which every step finds the same thing.
    @discardableResult
    private func run(_ reply: String, asked words: String = "", in context: ActionContext, asks: Bool = true) async throws -> HandsOutcome {
        var settings = HandsSettings(askBeforeRisky: asks)
        settings.asked = AskedChanges(in: words)
        return try await kit.loop(ScriptedBrain([reply]), listing: FakeListing(log: kit.log, context: context), settings: settings).run()
    }

    private var questions: [String] { kit.stage.questions.map(\.text) }
    private let terminal = ActionContext(app: AskKit.terminal, kind: .area)

    // MARK: - What changes the Mac

    func testWhoeverAskedForItIsNotAsked() async throws {
        let restart = ActionContext(app: AskKit.app("loginwindow", "com.apple.loginwindow"), kind: .button, name: "Restart")
        let outcome = try await run("@do menu \"Apple > Restart…\"\n@do click 5 5\n@do done \"It restarts.\"", asked: "Restart my Mac", in: restart)
        XCTAssertEqual(outcome, .done("It restarts."))
        XCTAssertEqual(questions, [])
        XCTAssertEqual(kit.performed.count, 2)
    }

    /// The menu item and the window behind it are one restart, so that is one question.
    func testWhoeverDidNotIsAskedOnce() async throws {
        let restart = ActionContext(app: AskKit.app("loginwindow", "com.apple.loginwindow"), kind: .button, name: "Restart")
        let outcome = try await run("@do menu \"Apple > Restart…\"\n@do click 5 5\n@do done \"It restarts.\"", asked: "Install the update", in: restart)
        XCTAssertEqual(outcome, .done("It restarts."))
        XCTAssertEqual(questions, ["“Restart…” restarts your Mac, and you didn't ask for that. Go ahead?"])
        XCTAssertEqual(kit.performed.count, 2)
    }

    func testANoLeavesTheMacAsItIs() async throws {
        kit.stage.answer = false
        let outcome = try await run("@do type \"sudo purge\\n\"\n@do done \"Done.\"", asked: "Free some memory", in: terminal)
        XCTAssertEqual(outcome, .stopped(.declined))
        XCTAssertEqual(kit.performed, [])
        XCTAssertEqual(kit.stage.questions.map(\.name), ["Return"], "neither Claude nor the list of questions gets the command")
        XCTAssertEqual(kit.stage.questions.map(\.deed), ["run that command"])
    }

    func testSudoInATerminal() async throws {
        let reply = "@do type \"ls\\nsudo purge\\n\"\n@do type \"sudo ls\\n\"\n@do done \"Done.\""
        try await run(reply, asked: "Free some memory", in: terminal)
        XCTAssertEqual(questions, ["“sudo purge” in Terminal runs with administrator rights, and you didn't ask for that. Go ahead?"], "once in a task")
        XCTAssertEqual(kit.stage.questions.map(\.words), ["This command in Terminal runs with administrator rights, and you didn't ask for that. Go ahead?"], "beside the command")
        XCTAssertEqual(kit.stage.questions.map(\.note.command), ["sudo purge"])
        try await run(reply, asked: "Run sudo purge", in: terminal)
        XCTAssertEqual(questions.count, 1)
        try await run(reply, asked: "Free some memory", in: terminal, asks: false)
        XCTAssertEqual(questions.count, 1, "with the switch off all of it is done")
    }

    func testAScriptFromTheInternet() async throws {
        let line = "/bin/bash -c \\\"$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)\\\""
        try await run("@do type \"\(line)\\n\"\n@do done \"Done.\"", asked: "Install Homebrew", in: terminal)
        XCTAssertEqual(questions, [])
        try await run("@do type \"\(line)\\n\"\n@do done \"Done.\"", asked: "Get my Mac ready for coding", in: terminal)
        XCTAssertEqual(questions.count, 1)
        XCTAssertTrue(questions[0].contains("runs a script straight from the internet"), questions[0])
        XCTAssertTrue(questions[0].contains("raw.githubusercontent.com"), questions[0])
    }

    /// One question for one step, about the worst of it.
    func testARiskThatIsThereAnywayIsAskedAboutAlone() async throws {
        try await run("@do type \"sudo rm -rf build\\n\"\n@do done \"Done.\"", asked: "Clean up", in: terminal)
        try await run("@do type \"ls\\nsudo purge\\nrm -rf build\\n\"\n@do done \"Done.\"", asked: "Clean up", in: terminal)
        XCTAssertEqual(questions, [
            "“sudo rm -rf build” in Terminal deletes something for good. Go ahead?", "“sudo purge; rm -rf build” in Terminal deletes something for good. Go ahead?",
        ], "the yes is for all of them")
    }

    func testALongCommandLosesItsMiddle() async throws {
        let path = String(repeating: "very-long-folder/", count: 20)
        try await run("@do type \"sudo cat /\(path)notes.txt | tee “copy”.txt\\n\"\n@do done \"Done.\"", in: terminal)
        let text = try XCTUnwrap(questions.first)
        XCTAssertLessThan(text.count, 260)
        XCTAssertTrue(text.hasPrefix("“sudo cat /very-long-folder/"), text)
        XCTAssertTrue(text.contains("notes.txt | tee copy.txt” in Terminal runs with"), "nothing in it ends the quote: \(text)")
        XCTAssertFalse(text.contains("\n"), "it is one sentence")
    }

    func testOwnStepsAreTheirOwnWish() async throws {
        let restart = ActionContext(app: AskKit.app("loginwindow", "com.apple.loginwindow"), kind: .button, name: "Restart")
        let tools = HandsTools(
            listing: FakeListing(log: kit.log, context: restart), hands: FakeHands(log: kit.log), settling: InstantSettling(log: kit.log), watcher: kit.watcher, poster: kit.poster
        )
        let steps = OwnSteps(tools: tools, stage: kit.stage)
        let click = HandStep(.click(.pixel(PicturePixel(x: 5, y: 5))), isSafe: true)
        let outcome = try await steps.run(on: [FakePictures.screen], asksBeforeRisky: true) { _ in [click] }
        XCTAssertEqual(outcome, .done(""))
        XCTAssertEqual(questions, [])
    }

    /// Another program has written them, or has said the short command. Nobody at the Mac may know of it.
    func testStepsOfAnotherProgramAreNobodysOwnWish() async throws {
        kit.stage.answer = false
        let restart = ActionContext(app: AskKit.app("loginwindow", "com.apple.loginwindow"), kind: .button, name: "Restart")
        let sudo = HandStep(.type(text: "sudo purge\n"), isSafe: true), click = HandStep(.click(.pixel(PicturePixel(x: 5, y: 5))), isSafe: true)
        for (step, context) in [(click, restart), (sudo, terminal)] {
            for isTask in [true, false] {
                let tools = HandsTools(
                    listing: FakeListing(log: kit.log, context: context), hands: FakeHands(log: kit.log), settling: InstantSettling(log: kit.log), watcher: kit.watcher,
                    poster: kit.poster
                )
                let steps = OwnSteps(tools: tools, stage: kit.stage, isTask: isTask)
                let outcome = try await steps.run(on: [FakePictures.screen], asksBeforeRisky: true, isTheirWish: isTask) { _ in [step] }
                XCTAssertEqual(outcome, .stopped(.declined), "\(step), \(isTask)")
            }
        }
        XCTAssertEqual(questions.count, 4)
        XCTAssertEqual(kit.performed, [])
    }

    /// Whoever asks for it stands in front of every kind of question, and what is said about it stays true.
    func testTheQuestionSaysForWhom() {
        let app = "Terminal"
        func asked(_ note: RiskNote, _ risk: Risk? = nil, by asker: String? = "Claude Code") -> RiskQuestion {
            var question = RiskQuestion(risk: risk, app: app, name: "Return")
            (question.note, question.asker) = (note, asker)
            return question
        }
        let sudo = RiskNote(change: .administrator, command: "sudo purge"), two = RiskNote(change: .administrator, command: "sudo purge\nsudo ls")
        XCTAssertEqual(asked(sudo).text, "For Claude Code: “sudo purge” in Terminal runs with administrator rights. Go ahead?")
        XCTAssertEqual(asked(sudo).words, "For Claude Code: This command in Terminal runs with administrator rights. Go ahead?")
        XCTAssertEqual(asked(two).words, "For Claude Code: These commands in Terminal run with administrator rights. Go ahead?")
        XCTAssertEqual(asked(RiskNote(isAgain: true), .send).text, "For Claude Code: “Return” in Terminal sends this again. Go ahead?")
        XCTAssertEqual(asked(RiskNote(), .send).text, "For Claude Code: “Return” in Terminal sends this. Go ahead?")
        XCTAssertEqual(asked(sudo, by: nil).words, "This command in Terminal runs with administrator rights, and you didn't ask for that. Go ahead?")
        let plain = asked(two).withoutCommand
        XCTAssertEqual(plain.text, "For Claude Code: “Return” in Terminal runs with administrator rights. Go ahead?")
        XCTAssertEqual(plain.words, plain.text)
    }

    // MARK: - The question

    /// They see what it is about before they are asked.
    func testTheEmberFliesToTheButtonFirst() async throws {
        let stage = ScriptedStage()
        var order: [String] = []
        stage.onApproach = { order += [$0.isAskedAbout ? "show" : "go"] }
        stage.onConfirm = { _ in order += ["ask"]; return true }
        let listing = FakeListing(log: kit.log, context: ActionContext(app: mail, kind: .button, name: "Send"))
        _ = try await kit.loop(ScriptedBrain(["@do click 5 5\n@do done \"Sent.\""]), listing: listing, stage: stage).run()
        XCTAssertEqual(order, ["show", "ask", "go"], "the ember is there already, and only now the marks go")
        XCTAssertEqual(kit.performed.count, 1)
    }

    func testSendingTheSameAgainSaysSo() async throws {
        let send = ActionContext(app: mail, kind: .button, name: "Send")
        try await run("@do click 5 5\n@do click 5 5\n@do done \"Sent.\"", in: send)
        XCTAssertEqual(questions, ["“Send” in Mail (Inbox) sends this. Go ahead?", "“Send” in Mail (Inbox) sends this again. Go ahead?"])
        let chat = ActionContext(app: AskKit.app("Slack", window: "Anna - Slack"), kind: .area, name: "Message to Anna")
        try await run("@do type \"Hi\\n\"\n@do type \"How are you?\\n\"\n@do done \"Sent.\"", in: chat)
        XCTAssertEqual(questions.suffix(2), Array(repeating: "“Return” in Slack (Anna - Slack) sends this. Go ahead?", count: 2), "that is a new message")
    }

    /// A lease has ten places for a signature.
    func testSigningIsAskedOnceForADocument() async throws {
        let page = AskKit.app("Safari", "com.apple.Safari", window: "Lease.pdf - Docusign")
        let outcome = try await run(
            "@do click 5 5\n@do click 5 5\n@do click 5 5\n@do done \"Signed.\"", in: ActionContext(app: page, kind: .button, name: "Sign here")
        )
        XCTAssertEqual(outcome, .done("Signed."))
        XCTAssertEqual(questions, ["“Sign here” in Safari (Lease.pdf - Docusign) signs this for you. Go ahead?"])
        XCTAssertEqual(kit.stage.questions.map(\.deed), ["sign it"])
        XCTAssertEqual(kit.performed.count, 3)
    }

    /// Two prices in a row are two things to pay for.
    func testPayingIsAskedAboutEachTime() async throws {
        let shop = ActionContext(app: AskKit.app("App Store", "com.apple.AppStore"), kind: .button, name: "$4.99")
        try await run("@do click 5 5\n@do click 5 5\n@do done \"Bought.\"", in: shop)
        XCTAssertEqual(questions, Array(repeating: "“$4.99” in App Store spends money. Go ahead?", count: 2))
    }

    func testATrialDoesNotSpendAnythingYet() async throws {
        for (name, words) in [
            ("Start free trial", "can cost you money"), ("Place bid", "can cost you money"), ("Upgrade for $4.99", "spends money"), ("Buy now", "spends money"),
            ("Place bid $45", "can cost you money"), ("Start free trial, then $9.99/month", "can cost you money"), ("Order $49.00", "spends money"),
        ] {
            let page = ActionContext(app: AskKit.app("Safari", "com.apple.Safari", window: "Shop"), kind: .button, name: name)
            try await run("@do click 5 5\n@do done \"Done.\"", in: page)
            XCTAssertEqual(questions.last, "“\(name)” in Safari \(words). Go ahead?")
        }
    }

    /// The yes was for the button with that name. If it is a restart by now, nobody was asked about that.
    func testWhatHasBecomeARestartMeanwhileIsNotPressed() async throws {
        let login = AskKit.app("loginwindow", "com.apple.loginwindow")
        let listing = ScriptedListing { _, earlier in
            Aim(point: CGPoint(x: 5, y: 5), context: ActionContext(app: login, kind: .button, name: earlier == 0 ? "Later" : "Restart"))
        }
        let brain = ScriptedBrain(["@do click e1\n", "It says Restart now."])
        _ = try await kit.loop(brain, listing: listing).run()
        XCTAssertEqual(kit.performed, [])
        XCTAssertEqual(questions, [])
    }
}
