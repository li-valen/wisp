import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// What a guide does when the person does something else.
@MainActor
final class GuideBetweenTests: GuideTestCase {
    // MARK: Something else is done

    func testNobodyIsAskedWhileTheyRest() async throws {
        let app = try await atExport()
        let lists = cutter.lists
        try await Task.sleep(for: .seconds(3))
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertLessThanOrEqual(cutter.lists - lists, 2)
        XCTAssertEqual(label(app), "Export To")
        XCTAssertEqual(heard.all.count, 2, "It is silent")
        await app.shutdown()
    }

    func testAnotherAppInBetweenChangesNothing() async throws {
        let app = try await atExport()
        cutter.goesToMessages()
        try await eventually("the ring is out of sight") { app.drawings.keeper.guides?.isInSight == false }
        try await Task.sleep(for: .seconds(2))
        cutter.goesToMessages(false)
        try await eventually("it is back") { app.drawings.keeper.guides?.isInSight == true }
        XCTAssertEqual(label(app), "Export To")
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertNotNil(slip(app))
        await app.shutdown()
    }

    /// The way back is known, so Claude is not needed for it.
    func testWhoeverClosesTheMenuIsShownItsTitleAgain() async throws {
        let app = try await atGIF()
        try await cutter.clicks(CGRect(x: 900, y: 600, width: 20, height: 20))
        try await shows("File", app)
        isRight(Layout.file, app)
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertEqual(heard.all.count, 3, "And nothing is said")
        try await cutter.clicks(Layout.file)
        try await shows("Export To", app)
        await app.shutdown()
    }

    /// A place says nothing without the window that it was in.
    func testAClickInAnotherAppIsNoStep() async throws {
        let app = try await atExport()
        cutter.goesToMessages()
        try await cutter.clicks(Layout.export)
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(app.guide.course?.step?.name, "Export To")
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    /// Something has opened that is not the menu, so its title would be no help.
    func testTheWrongLineInAMenuIsForClaude() async throws {
        let app = try await atGIF(Self.astray)
        try await cutter.clicks(Layout.movie)
        try await shows("Close", app)
        XCTAssertEqual(StubAPI.questions.count, 2)
        await app.shutdown()
    }

    /// Nobody has to click on "Export To": the menu behind it opens by itself.
    func testPointingAtAMenuIsEnough() async throws {
        let app = try await atExport()
        cutter.pointsAtExport()
        try await shows("GIF", saying: "And GIF.", app)
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    func testAWrongGuessIsShownToNobody() async throws {
        let guess = Self.first.replacingOccurrences(of: "item \"Export To\" \"Now", with: "item \"Share As\" \"Now")
        let app = try wisp(guess, Self.ring(Layout.export, "Export To") + "Export To, in the middle.\n@until click")
        app.ask(Self.howTo)
        try await shows("File", app)
        try await cutter.clicks(Layout.file)
        try await shows("Export To", saying: "Export To, in the middle.", app)
        XCTAssertEqual(StubAPI.questions.count, 2)
        XCTAssertFalse(heard.all.contains("Now Export To, further down."))
        await app.shutdown()
    }

    func testWhoeverIsFasterThanTheRingIsNotHeldUp() async throws {
        let app = try wisp(Self.first)
        app.ask(Self.howTo)
        try await shows("File", app)
        try await cutter.clicks(Layout.file)
        try await cutter.clicks(Layout.export)
        try await shows("GIF", saying: "And GIF.", app)
        XCTAssertFalse(heard.all.contains("Now Export To, further down."))
        XCTAssertEqual(slip(app), "Make a GIF, step 3")
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    /// Its picture is old by then, and a ring from that would lie on something else.
    func testAClickWhileClaudeLooksMakesItLookAgain() async throws {
        let app = try await atGIF(Self.name, Self.astray)
        StubAPI.pace = 0.15
        try await cutter.clicks(Layout.gif)
        try await eventually("Claude looks") { StubAPI.questions.count == 2 }
        try await cutter.clicks(Layout.preview)
        try await shows("Close", app)
        XCTAssertEqual(StubAPI.questions.count, 3)
        XCTAssertFalse(heard.all.contains("Short enough."))
        await app.shutdown()
    }

    func testWhoeverGoesOnClickingGetsNoMorePictures() async throws {
        let app = try await atGIF(Self.name, Self.name, Self.name, Self.name, Self.name, Self.name, Self.name, Self.name)
        StubAPI.pace = 0.15
        try await cutter.clicks(Layout.gif)
        try await eventually("Claude looks") { StubAPI.questions.count == 2 }
        for _ in 1 ... 5 {
            try await cutter.clicks(Layout.preview)
            try await Task.sleep(for: .milliseconds(500))
        }
        XCTAssertLessThanOrEqual(StubAPI.questions.count - 1, 3, "The first one, and twice anew")
        await app.shutdown()
    }

    func testAStepWithoutARingIsNoticedAsWell() async throws {
        let app = try await atGIF("Wait until it is finished.\n@until see \"Done\"", Self.done)
        try await cutter.clicks(Layout.gif)
        try await eventually("it waits", within: 8) { app.guide.watch?.step?.ends == [.see("Done")] }
        XCTAssertTrue(app.drawings.watchers.contains(.guide), "Or nobody would look")
        cutter.scene.withLock { ($0.place, $0.changedAt) = (.saved, .now) }
        try await eventually("it is over", within: 8) { app.guide.course == nil }
        XCTAssertEqual(StubAPI.questions.count, 3)
        await app.shutdown()
    }

    func testAWindowThatIsMovedTakesItsRingAlong() async throws {
        let app = try await atGIF(Self.name)
        try await cutter.clicks(Layout.gif)
        try await shows("Name", app)
        cutter.movesWindow(by: CGVector(dx: 50, dy: 20))
        try await eventually("it is at its place") { self.label(app) == "Name" && app.drawings.keeper.guides?.isInSight == true }
        await app.shutdown()
    }

    func testAClickBeforeTheVoiceIsDoneGoesOn() async throws {
        makeVoice = { [heard] in
            let voice = PatientSynthesizer()
            (voice.length, voice.onSpeak) = (4, { heard.add($0) })
            return voice
        }
        let app = try wisp(Self.first)
        app.ask(Self.howTo)
        try await eventually("the ring is there", within: 8) { self.label(app) == "File" && app.guide.watch?.step != nil }
        try await Task.sleep(for: .milliseconds(150))
        try await cutter.clicks(Layout.file)
        try await shows("Export To", app)
        await app.shutdown()
    }

    /// The ring is there as soon as its line is, and the rest of the answer takes another second.
    func testAClickBeforeTheAnswerIsWholeGoesOn() async throws {
        let app = try wisp()
        let lines = Self.first.components(separatedBy: "\n").map { $0 + "\n" }
        StubAPI.script([lines])
        StubAPI.pace = 0.3
        app.ask(Self.howTo)
        try await eventually("the ring is there", within: 8) { self.label(app) == "File" }
        XCTAssertNil(app.guide.watch?.step)
        try await cutter.clicks(Layout.file)
        try await shows("Export To", app)
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    func testAfterTwoLooksThatBroughtNothingItWaitsForAWord() async throws {
        let app = try await atGIF(Self.drag, Self.almost, Self.almost, Self.name)
        try await cutter.clicks(Layout.gif)
        try await shows("End", app)
        for length in [0.9, 0.8] {
            let count = heard.all.count
            try await cutter.drags(to: length)
            try await eventually("it was looked at", within: 8) { self.heard.all.count > count && app.phase == .idle }
        }
        XCTAssertEqual(StubAPI.questions.count, 4)
        try await cutter.drags(to: 0.7)
        try await Task.sleep(for: .seconds(2.5))
        XCTAssertEqual(StubAPI.questions.count, 4, "It does not ask in circles")
        app.ask("next")
        try await shows("Name", app)
        await app.shutdown()
    }

    /// The handle is not there any more, and where it is only a picture can tell.
    func testWhatWasDraggedAwayLeavesNoRingBehind() async throws {
        let app = try await atGIF(Self.drag, Self.almost, Self.ring(Layout.handle(0.8), "End") + "Here is the end now. Pull it further.\n@until hand")
        try await cutter.clicks(Layout.gif)
        try await shows("End", app)
        try await cutter.drags(to: 0.8)
        XCTAssertNil(label(app))
        try await eventually("it says what is missing", within: 8) { self.heard.all.last == Self.almost && app.phase == .idle }
        XCTAssertNil(label(app))
        app.ask("where?")
        try await shows("End", saying: "Here is the end now.", app)
        isRight(Layout.handle(0.8), app)
        XCTAssertTrue(try sent(3).prompt.contains("They are stuck"))
        await app.shutdown()
    }
}
