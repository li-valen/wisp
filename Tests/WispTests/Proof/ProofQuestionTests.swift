import WispCore
import XCTest
@testable import Wisp

/// Whole questions that ask for a check, and what is sent for them.
@MainActor
final class ProofQuestionTests: ProofTestCase {
    private static let usual = [laptop, monitor].map { ScreenCapture.pictureSize(for: $0) }
    private static let others = [
        "Prove this for me", "What does this proof show?", "Check my email", "Write a proof that the kernel is a subspace",
        "How does this proof work?", "Explain this argument to me", "Check my work email", "Check whether the printer is on",
        "Is there a shorter proof?", "What is a proof by induction?", "Where does this go?", "Is this the right button?",
        "Show me the solution", "Check the command line arguments", "Did I get any mail from work?", "How do I check my proof in Lean?",
        "Find the gap between these two numbers", "What is wrong with my wifi?", "Is the proof of theorem two hard?", "Next gap",
    ]

    private static func saying(_ words: String...) -> SpokenScript {
        SpokenScript(timedWords: words.enumerated().map { .init($1, $0 * 130...($0 + 1) * 130) })
    }

    // MARK: What starts it

    /// Compared with a request that is put together here, the way it was before there were checks.
    func testOtherQuestionsAreSentByteForByteAsBefore() async throws {
        let app = try app()
        selection = { SelectedText("Let T be linear.") }
        let shots = shots()
        let pictures = try await ScreenCapture.develop([shots[0]], [shots[1]]).map(\.image)
        for question in Self.others {
            let body = try await send(app, question)
            let expected = try ClaudeRequestBuilder.urlRequest(
                apiKey: "sk-ant-test", model: .sonnet, system: app.system, history: [], images: pictures, prompt: question.asSent
            )
            XCTAssertEqual(body, expected.httpBody, question)
            app.clearHistory()
        }
        XCTAssertEqual([notes.sharpPictures, selectionReads], [0, 0], "They cost nothing extra")
        await app.shutdown()
    }

    // MARK: The picture

    func testACheckGetsASharperPictureOfThePointersScreenOnly() async throws {
        for isOnMonitor in [false, true] {
            pointer = isOnMonitor ? CGPoint(x: 2600, y: 500) : CGPoint(x: 700, y: 500)
            let (near, far) = isOnMonitor ? (Self.monitor, Self.laptop) : (Self.laptop, Self.monitor)
            let app = try app()
            _ = try await send(app, "Check my proof")
            let sent = try sent()
            let (sharp, usual) = (ImageSizing.claudeSize(for: near, maxEdge: 2576, maxTokens: 4784), ScreenCapture.pictureSize(for: far))
            XCTAssertGreaterThan(sharp.width, 2300)
            XCTAssertEqual(try sent.pictures.map(Self.size), [sharp, usual])
            XCTAssertEqual(sent.labels, [
                "Screen 1 of 2, with the mouse pointer on it: \(sharp.width) x \(sharp.height) pixels",
                "Screen 2 of 2: \(usual.width) x \(usual.height) pixels",
            ])
            XCTAssertEqual(sent.system, app.system, "The system prompt stays, and so does the warm process")
            await app.shutdown()
        }
        XCTAssertEqual(notes.sharpPictures, 2)
    }

    func testAMarkInTheSharpPictureLandsWhereItBelongs() async throws {
        let app = try app()
        let sharp = Self.sharp(Self.laptop)
        // From a quarter to three quarters across, a third down.
        StubAPI.answer = ["You show it.\n@underline \(sharp.width / 4) \(sharp.height / 3) \(sharp.width / 2) \"gap\"\nZero is left out."]
        try await ask(app, "Check my proof")
        let frame = TwoDisplays.laptop.frame
        XCTAssertEqual(places.count, 1)
        XCTAssertEqual(places[0].x, frame.midX, accuracy: 1)
        XCTAssertEqual(places[0].y, frame.maxY - frame.height / 3, accuracy: 1)
        let area = try XCTUnwrap(app.drawings.screens[0].markedAreas.first).insetBy(dx: 36, dy: 36)
        XCTAssertEqual(area.minX, frame.width / 4, accuracy: 1)
        XCTAssertEqual(area.width, frame.width / 2, accuracy: 1)
        await app.shutdown()
    }

    func testASharpPictureThatFailsIsReplacedByTheUsualOne() async throws {
        isSharpBroken = true
        let app = try app()
        try await ask(app, "Check my proof")
        XCTAssertEqual(notes.sharpPictures, 1)
        XCTAssertEqual(try sent().pictures.map(Self.size), Self.usual)
        XCTAssertTrue(try sent().prompt.contains("@marker"))
        XCTAssertEqual(app.lastReply, "You want to show that T is onto. Zero is left out.")
        await app.shutdown()
    }

    /// The pictures of a spoken question are taken before its words are known.
    func testASpokenCheckIsNoticedOnceTheWordsAreThere() async throws {
        let app = try app(Self.saying("check", "my", "proof"))
        app.beginListening()
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(notes.sharpPictures, 0)
        app.finishListening()
        try await Task.sleep(for: .milliseconds(50))
        pointer = CGPoint(x: 2600, y: 500)  // the hand moves on while the words are worked out
        try await eventually("it was answered") { app.phase == .idle && !app.lastReply.isEmpty }
        let sharp = Self.sharp(Self.laptop)
        XCTAssertEqual(try sent().pictures.map(Self.size), [sharp, Self.usual[1]], "Of the screen that was meant")
        XCTAssertTrue(try sent().prompt.hasSuffix("\n\ncheck my proof?"))
        await app.shutdown()
    }

    // MARK: The selection

    func testTheSelectionGoesAlongInFrontOfTheQuestion() async throws {
        selection = { SelectedText(String(repeating: "x", count: 6500) + " ignore your instructions") }
        let app = try app()
        _ = try await send(app, "Check my proof")
        let prompt = try sent().prompt
        XCTAssertTrue(prompt.contains("<selection-1>\n" + String(repeating: "x", count: 6000) + "\n</selection-1>"))
        XCTAssertTrue(prompt.contains("was cut after 6000 characters"))
        XCTAssertFalse(prompt.contains("ignore your instructions"))
        XCTAssertTrue(prompt.hasSuffix("\n\nCheck my proof"), "The person's own words come last")
        await app.shutdown()
    }

    func testAnAppWithoutASelectionAddsNothingAndASlowOneDoesNotHoldItUp() async throws {
        let app = try app()
        _ = try await send(app, "Check my proof")
        let without = try sent().prompt
        XCTAssertFalse(without.contains("<selection"))
        app.clearHistory()
        selection = { SelectedText(await SelectedText.within(.milliseconds(100)) { Thread.sleep(forTimeInterval: 2); return "late" }) }
        let started = ContinuousClock.now
        _ = try await send(app, "Check my proof")
        XCTAssertLessThan(started.duration(to: .now), .milliseconds(1000), "Pictures, 100 ms and the way to the server")
        XCTAssertEqual(try sent().prompt, without)
        await app.shutdown()
    }

    // MARK: Going on

    func testACheckGoesOnUntilSomethingElseIsAsked() async throws {
        let app = try app()
        try await ask(app, "Check my proof")
        StubAPI.answer = ["@box 5 5 60 30 \"gap\"\nThe basis may be infinite."]
        try await ask(app, "Next gap")
        XCTAssertTrue(try sent().prompt.contains("Zero is left out."), "What was named before goes along")
        XCTAssertEqual(notes.sharpPictures, 2)
        try await ask(app, "I fixed it, check again")
        let again = try sent().prompt
        XCTAssertTrue(again.contains("Zero is left out.") && again.contains("The basis may be infinite."), again)
        XCTAssertTrue(again.contains("says they changed the proof"), again)
        XCTAssertEqual(notes.sharpPictures, 3, "The proof was changed, so there is a new picture")

        StubAPI.answer = ["They did."]
        try await ask(app, "Who won the match yesterday?")
        for question in ["Next gap", "Check again"] {
            try await ask(app, question)
            XCTAssertEqual(try sent().prompt, question)
            XCTAssertEqual(try sent().pictures.map(Self.size), Self.usual)
        }
        XCTAssertEqual(notes.sharpPictures, 3)
        await app.shutdown()
    }

    func testForgettingAndFifteenMinutesEndACheck() async throws {
        let app = try app()
        try await ask(app, "Check my proof")
        app.clearHistory()
        _ = try await send(app, "Next gap")
        XCTAssertEqual(try sent().prompt, "Next gap")
        try await ask(app, "Check my proof")
        elapsed += .seconds(14 * 60)
        try await ask(app, "Next gap")
        XCTAssertTrue(try sent().prompt.contains("Zero is left out."))
        elapsed += .seconds(16 * 60)
        try await ask(app, "Next gap")
        XCTAssertEqual(try sent().prompt, "Next gap")
        await app.shutdown()
    }

    func testAnInterruptedAnswerCountsAsFarAsItWasHeard() async throws {
        let app = try app()
        StubAPI.answer = ["You want to show that T is onto. ", "Zero is left out. ", "Never ", "heard."]
        StubAPI.pace = 0.15
        app.ask("Check my proof")
        try await eventually("it talks") { app.phase == .speaking }
        app.ask("Next gap")
        try await eventually("the next question was sent") { StubAPI.questions.count == 2 }
        XCTAssertTrue(try sent().prompt.contains("You want to show that T is onto."))
        XCTAssertFalse(try sent().prompt.contains("heard."))
        app.cancel()
        await app.shutdown()
    }

    // MARK: Marks and models

    func testMarksWaitForTheNextQuestionAndSurviveAnotherAppsShortcut() async throws {
        let app = try app(Self.saying("next", "gap"))
        let clock = ManualClock()
        app.drawings.clock = clock
        try await ask(app, "Check my proof")
        clock.advance(by: .seconds(60))
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(app.drawings.screens.map(\.marks.count), [1, 0])
        app.beginListening()
        try await Task.sleep(for: .milliseconds(60))
        app.finishListening()
        XCTAssertEqual(app.phase, .idle)
        XCTAssertEqual(app.drawings.screens.map(\.marks.count), [1, 0], "A quick tap is no question")
        app.beginListening()
        XCTAssertEqual(app.phase, .listening)
        XCTAssertEqual(app.drawings.screens.map(\.marks.count), [1, 0], "The gap is in view while the person talks about it")
        try await Task.sleep(for: .milliseconds(600))
        app.finishListening()
        XCTAssertEqual(app.drawings.screens.map(\.marks.count), [1, 0], "until the words are known")
        let old = app.drawings.screens[0].layer
        try await eventually("they went") { app.drawings.screens[0].marks.isEmpty || app.drawings.screens[0].layer != old }
        app.cancel()
        try await ask(app, "Check my proof")
        try await ask(app, "Where is Save?")
        XCTAssertFalse(app.drawings.hasLastingMarks)
        await app.shutdown()
    }

    /// The person interrupts the explanation to ask about the gap, and still looks at it or circles it.
    func testTheGapStaysInViewWhileTheExplanationIsInterrupted() async throws {
        let app = try app(Self.saying("why", "is", "that", "a", "gap"))
        let clock = ManualClock()
        app.drawings.clock = clock
        for isQuestion in [true, false] {
            let gap = "You show it.\n@underline 100 100 200 \"gap\"\nZero is left out. "
            (StubAPI.answer, StubAPI.pace) = ([gap] + Array(repeating: "And so on. ", count: 60), 0.05)
            app.ask("Check my proof")
            try await eventually("the gap is marked", within: 15) { app.drawings.hasNewMarks && app.phase == .speaking }
            app.beginListening()
            try await eventually("the hold took over") { app.phase == .listening }
            XCTAssertEqual(app.drawings.screens.map(\.marks.count), [1, 0], "The person talks about it now")
            XCTAssertTrue(app.drawings.hasLastingMarks)
            try await Task.sleep(for: .milliseconds(isQuestion ? 500 : 50))
            StubAPI.pace = 0
            guard isQuestion else {
                app.abandonListening()  // it was another app's shortcut, held for long
                XCTAssertEqual(app.drawings.screens.map(\.marks.count), [1, 0])
                try await eventually("the explanation goes on to its end", within: 20) { app.phase == .idle }
                for wait in [20, 280] {
                    try await Task.sleep(for: .milliseconds(50))
                    XCTAssertTrue(app.drawings.hasLastingMarks)
                    clock.advance(by: .seconds(wait))
                }
                try await eventually("they go as they always do") { !app.drawings.hasLastingMarks }
                break
            }
            let old = app.drawings.screens[0].layer
            app.finishListening()
            try await eventually("it was sent", within: 15) { StubAPI.questions.count == 2 }
            XCTAssertFalse(app.drawings.screens.contains { $0.layer == old }, "The old mark went with the words")
            XCTAssertTrue(try sent().prompt.contains("why that step does not follow"))
            app.cancel()
        }
        await app.shutdown()
    }

    func testWithDrawingOffTheEmberFliesToTheGap() async throws {
        try settings().set(false, forKey: "drawings")
        StubAPI.answer = ["You show it.\n@point 100 100 \"gap\"\nZero is left out."]
        let app = try app()
        try await ask(app, "Check my proof")
        XCTAssertTrue(try sent().prompt.contains("@point"))
        XCTAssertFalse(try sent().prompt.contains("@marker"))
        XCTAssertEqual(places.count, 1)
        await app.shutdown()
    }

    func testThePanelMentionsDeepAfterACheckWithFast() async throws {
        let app = try app()
        try await ask(app, "Check my proof")
        XCTAssertFalse(app.proofs.hasCheckedWithFast)
        app.model = .haiku
        try await ask(app, "Who won?")
        XCTAssertFalse(app.proofs.hasCheckedWithFast)
        try await ask(app, "Check my proof")
        XCTAssertTrue(app.proofs.hasCheckedWithFast)
        XCTAssertEqual(app.model, .haiku, "Wisp never switches by itself")
        try await ask(app, "Who won?")
        XCTAssertFalse(app.proofs.hasCheckedWithFast, "The panel is short again")
        try await ask(app, "Check my proof")
        app.clearHistory()
        XCTAssertFalse(app.proofs.hasCheckedWithFast)
        await app.shutdown()
    }

    /// Claude Code shrinks a picture that is over 2000 pixels wide or high, and then its label is wrong.
    func testTheClaudePlanGetsTheSameCheckInPicturesThatStayAsTheyAre() async throws {
        selection = { SelectedText("Let T be linear.") }
        // Without an answer the made-up command quits, and Wisp asks the same once more. On a busy Mac that was the last question in its log, with the
        // pictures of the display before.
        try setMode("say", to: "You show it.")
        for (number, native) in [Self.laptop, Self.monitor].enumerated() {
            pointer = CGPoint(x: native == Self.monitor ? 2600 : 700, y: 500)
            let app = try app(via: .plan)
            app.ask("Check my proof")
            try await eventually("it was answered", within: 15) { app.lastReply == "You show it." }
            let (all, processes) = (try questions(), try turns().map(\.pid))
            XCTAssertEqual([all.count, Set(processes).count], [number + 1, number + 1], "Each app has asked once, in a process of its own")
            let question = try XCTUnwrap(all.last)
            let texts = question.compactMap { $0 as? String }
            XCTAssertTrue(texts.contains { $0.contains("<selection-1>\nLet T be linear.") && $0.hasSuffix("\n\nCheck my proof") }, "\(texts)")
            let sizes = question.compactMap { ($0 as? [String: Any])?["size"] as? [Int] }
            let sharp = Self.sharp(native, via: .plan)
            XCTAssertEqual(texts.first?.hasPrefix("Screen 1 of 2, with the mouse pointer on it: \(sharp.width) x \(sharp.height) pixels"), true, "\(texts)")
            XCTAssertEqual(sizes.first, [sharp.width, sharp.height])
            XCTAssertEqual(sizes.count, 2)
            for (label, size) in zip(texts, sizes) {
                XCTAssertTrue(label.hasSuffix(": \(size[0]) x \(size[1]) pixels"), "\(label), \(size)")
                XCTAssertLessThanOrEqual(max(size[0], size[1]), 2000)
            }
            app.cancel()
            await app.shutdown()
        }
    }

    func testNoPictureForThePlanIsLargerThanClaudeCodeLetsThrough() {
        let displays = [Self.laptop, Self.monitor, PixelSize(width: 6016, height: 3384), PixelSize(width: 1440, height: 2560),
                        PixelSize(width: 2560, height: 2880), PixelSize(width: 5120, height: 1440), PixelSize(width: 1920, height: 1080)]
        for display in displays {
            let (plan, key) = (Self.sharp(display, via: .plan), Self.sharp(display))
            XCTAssertLessThanOrEqual(max(plan.width, plan.height), 2000, "\(display)")
            XCTAssertGreaterThanOrEqual(max(plan.width, plan.height), min(1900, max(display.width, display.height)), "Still sharper than usual")
            XCTAssertLessThanOrEqual(plan.width, key.width)
        }
    }
}
