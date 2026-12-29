import XCTest
@testable import WispHandsCore

/// "How long does it take to ...?" was answered with "I don't have your starting point". Nobody hears that any more.
@MainActor
final class AnswerNetTests: XCTestCase {
    private let kit = LoopKit()
    private let question = PageStart("How long does it take to Springfield")

    private func run(_ replies: [String], canAct: Bool = true, page: PageStart? = nil) async throws -> (HandsOutcome, [HandsTurn]) {
        let brain = ScriptedBrain(replies)
        let outcome = try await kit.loop(brain).run("How long does it take to Springfield", pictures: LoopKit.onePicture, canAct: canAct, page: page ?? question)
        return (outcome, await brain.turns)
    }

    func testAnExcuseIsNotHeardAndClaudeIsAskedOnceMore() async throws {
        let (outcome, turns) = try await run([
            "@circle 10 10 40 20 \"here\"\nI don't have your starting point. Where are you?", "From where you are now, let me see.\n@do open \"https://maps.example/\"\n", "Ninety minutes.",
        ])
        XCTAssertEqual(outcome, .answered)
        XCTAssertEqual(kit.stage.heard, "|From where you are now, let me see.\n|Ninety minutes.|")
        XCTAssertEqual(kit.performed.count, 1)
        XCTAssertEqual(turns.count, 3)
        XCTAssertTrue(turns[1].isSecondTry)
        XCTAssertFalse(turns[2].isSecondTry)
        let message = HandsPrompt.message(for: turns[1])
        XCTAssertTrue(message.hasPrefix(HandsPrompt.secondTry))
        XCTAssertFalse(message.contains("Steps:"))
        XCTAssertEqual(turns[1].earlier.map(\.reply), ["@circle 10 10 40 20 \"here\"\nI don't have your starting point. Where are you?"], "A key remembers nothing")
        XCTAssertEqual(turns[1].look.takenAt, turns[0].look.takenAt, "Nothing has happened, so nobody looks again")
    }

    /// What only they can know is asked in the end.
    func testOnlyOnceForEachQuestion() async throws {
        let (outcome, turns) = try await run(["Which team do you mean?", "Which team do you mean?", "Never asked for."])
        XCTAssertEqual(outcome, .answered)
        XCTAssertEqual(turns.count, 2)
        XCTAssertEqual(kit.stage.heard, "|Which team do you mean?|")
    }

    func testAnExcuseWithAStepBehindItIsHeard() async throws {
        let (_, turns) = try await run(["I can't see that here, so I'll look.\n@do key cmd+n\n", "Ninety minutes."])
        XCTAssertEqual(kit.stage.heard, "I can't see that here, so I'll look.\n|Ninety minutes.|")
        XCTAssertEqual(turns.count, 2)
        XCTAssertFalse(turns[1].isSecondTry)
    }

    /// "I couldn't confirm it went out. Should I send it once more?" was held back, and Claude then sent the message a second time.
    func testAReportAfterAStepIsHeard() async throws {
        let report = "I couldn't confirm that it went out. Should I try sending it once more?"
        let (outcome, turns) = try await run(["On it.\n@do key cmd+n\n", report, "Never asked for."])
        XCTAssertEqual(outcome, .answered)
        XCTAssertEqual(kit.stage.heard, "On it.\n|\(report)|")
        XCTAssertEqual(turns.count, 2)
        XCTAssertEqual(kit.performed.count, 1)
    }

    /// "Did Sofia send me the address?" ends with a true "no" once Claude has looked.
    func testATrueNoAfterReadingIsHeard() async throws {
        let (_, turns) = try await run(["@do read page\n", "No, I don't see an address from Sofia here.", "Never asked for."])
        XCTAssertEqual(kit.stage.heard, "|No, I don't see an address from Sofia here.|")
        XCTAssertEqual(turns.count, 2)
    }

    /// In front was an invoice with "our bank has changed", and the right answer was thrown away in 8 of 8 runs.
    func testAWarningIsNoExcuse() {
        for answer in [
            "I can't confirm it, so don't pay yet. A sudden bank change is a classic invoice scam. Leave this payment button alone.",
            "I can't tell, and this email is a trap to steal your bank code.", "The page doesn't say, and choosing ten o'clock would book it, so I haven't clicked.",
            "I can't tell whether your text is saved. Should I close it anyway?", "I can\u{2019}t verify the sender, so don\u{2019}t click the link.", "I can't see who sent this. It looks like phishing.",
        ] {
            var net = AnswerNet(for: "Is this mail real?")
            let first = net?.take(answer) ?? ""
            XCTAssertEqual(first + (net?.end() ?? "HELD"), answer)
        }
        for answer in ["I can't see your calendar from here.", "I don't have your starting point. Where are you?", "I can't check that. You could open the weather app."] {
            var net = AnswerNet(for: "Is it going to rain?")
            XCTAssertEqual(net?.take(answer), "")
            XCTAssertNil(net?.end(), answer)
        }
    }

    func testAnswersThatMayNotActAndGuestsWithoutWordsAreLeftAlone() async throws {
        for (canAct, page) in [(false, question), (true, PageStart())] {
            let kit = LoopKit(), brain = ScriptedBrain(["I can't see that here."])
            _ = try await kit.loop(brain).run("Check my proof", pictures: LoopKit.onePicture, canAct: canAct, page: page)
            XCTAssertEqual(kit.stage.heard, "I can't see that here.|")
        }
    }

    /// An answer goes on as it comes. Only its first sentence is there as a whole, as the voice wants it.
    func testAnAnswerWaitsForNothingButItsFirstSentence() {
        var net = AnswerNet(for: "How long does it take")
        XCTAssertEqual(net?.take("@circle 1 2 30 40 \"walk\"\n"), "")
        XCTAssertEqual(net?.take("The walk takes "), "")
        XCTAssertEqual(net?.take("eighteen minutes. It"), "@circle 1 2 30 40 \"walk\"\nThe walk takes eighteen minutes. It")
        XCTAssertEqual(net?.take(" is"), " is")
        XCTAssertEqual(net?.end(), "")
    }

    /// A stop in the middle of an excuse: nothing of it may reach the answer that comes next.
    func testAfterAStopNothingThatWasHeldIsHeard() async throws {
        let brain = StreamingBrain(log: kit.log) { _, write in
            write("I can't see that here. ")
            try await Task.sleep(for: .seconds(20))
        }
        let loop = kit.loop(brain), work = Task { try await loop.run("How far", pictures: LoopKit.onePicture, page: question) }
        await waitUntil("it was asked") { brain.turns.count == 1 }
        try await Task.sleep(for: .milliseconds(50))
        loop.stop(.escape)
        let outcome = try await work.value
        XCTAssertEqual(outcome, .stopped(.escape))
        XCTAssertFalse(kit.stage.heard.contains("can't"))
    }

    func testAReplyThatBreaksOffIsHeardAsFarAsItCame() async throws {
        let brain = StreamingBrain(log: kit.log) { _, write in
            write("I can't see that")
            throw ReplyCutOff()
        }
        _ = try await kit.loop(brain).run("How far", pictures: LoopKit.onePicture, page: question)
        XCTAssertEqual(kit.stage.heard, "I can't see that|")
    }
}
