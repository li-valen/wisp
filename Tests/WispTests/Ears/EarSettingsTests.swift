import AVFoundation
import Speech
import WispCore
import XCTest
@testable import Wisp

/// What is chosen, what there is to choose from, and what follows the choice.
@MainActor
final class EarSettingsTests: EarsTestCase {
    // MARK: - Choosing

    func testTheChoiceIsKeptAndCountsAfterARestart() async throws {
        let ears = try ears()
        XCTAssertEqual(choosy.used, [EarChoice()], "nothing was chosen yet")
        ears.shown()
        await ears.settle()
        ears.listen(with: Made.studio.id)
        ears.listen(for: "da")
        let chosen = EarChoice(microphone: .init(id: "studio", name: "Studio Mic"), language: "da")
        XCTAssertEqual(choosy.used.last, chosen)

        choosy = ChoosyEars()
        XCTAssertEqual(try self.ears().choice, chosen)
        XCTAssertEqual(choosy.used, [chosen], "told at launch, before the first question")
        ears.listen(with: nil)
        ears.listen(for: nil)
        XCTAssertEqual(try self.ears().choice, EarChoice())
    }

    func testChoosingTheSameAgainDoesNothing() async throws {
        let ears = try ears()
        ears.shown()
        await ears.settle()
        ears.listen(for: "da")
        let count = choosy.used.count
        ears.listen(for: "da")
        XCTAssertEqual(choosy.used.count, count)
    }

    /// It was pulled out while the menu was open.
    func testAMicrophoneThatIsNotThereCannotBeChosen() async throws {
        let ears = try ears()
        ears.shown()
        await ears.settle()
        ears.listen(with: "gone")
        XCTAssertNil(ears.choice.microphone)
    }

    // MARK: - What there is

    func testTheMenuFollowsWhatIsPluggedInWhileItIsShown() async throws {
        let ears = try ears()
        ears.shown()
        await ears.settle()
        XCTAssertEqual(ears.microphones, [Made.builtIn, Made.airPods, Made.studio])
        XCTAssertEqual(ears.standard, Made.builtIn)
        XCTAssertEqual(ears.languages, Self.languages)
        ears.listen(with: Made.studio.id)
        XCTAssertNil(ears.missingMicrophone)

        made.disconnect(Made.studio)
        try await eventually("it is missing") { ears.missingMicrophone?.name == "Studio Mic" }
        XCTAssertEqual(ears.choice.microphone?.id, "studio", "it stays chosen")
        made.connect(Made.studio)
        try await eventually("it is back") { ears.missingMicrophone == nil }
        made.makeStandard(Made.airPods)
        try await eventually("macOS took another one") { ears.standard == Made.airPods }

        ears.hidden()
        XCTAssertEqual(made.watcherCount, 0, "nobody looks")
    }

    func testNothingIsCalledMissingBeforeSomebodyLooked() async throws {
        EarChoice(microphone: .init(id: "studio", name: "Studio Mic")).save(in: try settings())
        let ears = try ears()
        XCTAssertNil(ears.missingMicrophone)
        ears.shown()
        await ears.settle()
        XCTAssertNil(ears.missingMicrophone)
        ears.hidden()
    }

    /// Danish was added in System Settings meanwhile.
    func testComingBackLooksAgain() async throws {
        let ears = try ears()
        ears.listen(for: "da")
        XCTAssertEqual(ears.way, .throughApple(Locale(identifier: "da-DK")))
        choosy.ways["da"] = .onThisMac(Locale(identifier: "da-DK"))
        let looks = choosy.looks
        ears.look()
        XCTAssertEqual(ears.way, .onThisMac(Locale(identifier: "da-DK")))
        XCTAssertEqual(choosy.looks, looks + 1)
        await ears.settle()
    }

    // MARK: - In System Settings

    /// The first click there is one outside of the panel, which would take away what it says to do.
    func testThePanelStaysOpenUntilTheLanguageIsOnThisMac() async throws {
        let ears = try ears()
        ears.listen(for: "da")
        XCTAssertFalse(ears.isWaitingForUser)
        ears.openSettings()
        XCTAssertTrue(ears.isWaitingForUser)
        try await Task.sleep(for: .milliseconds(1_200))
        XCTAssertTrue(ears.isWaitingForUser, "nothing was added yet")
        XCTAssertTrue(ears.languages.isEmpty, "and nobody looked for more than this one")
        choosy.ways["da"] = .onThisMac(Locale(identifier: "da-DK"))
        try await eventually("the panel says so by itself") { ears.way == .onThisMac(Locale(identifier: "da-DK")) && !ears.isWaitingForUser }
        await ears.settle()
        XCTAssertEqual(ears.languages, Self.languages, "it is in another part of the menu now")
    }

    func testSettingsThatDoNotOpenAreNotWaitedFor() throws {
        let ears = try ears()
        ears.listen(for: "da")
        opensSettings = false
        ears.openSettings()
        XCTAssertFalse(ears.isWaitingForUser)
        XCTAssertNotNil(ears.problem)
        opensSettings = true
        ears.openSettings()
        XCTAssertTrue(ears.isWaitingForUser)
        XCTAssertNil(ears.problem)
        ears.hidden()
        XCTAssertFalse(ears.isWaitingForUser)
    }

    /// A window that is gone may not tell its views so until it is shown again.
    func testClosingThePanelEndsItAll() async throws {
        let app = try listeningApp()
        let window = panel(app)
        for close in [{ $0.isPanelOpen = false }, { $0.isShowingMore = false }] as [(AppState) -> Void] {
            app.isPanelOpen = true
            app.isShowingMore = true
            settle(window)
            XCTAssertEqual(made.watcherCount, 1)
            app.ears.listen(for: "da")
            XCTAssertFalse(app.isWaitingForUser)
            app.ears.openSettings()
            XCTAssertTrue(app.isWaitingForUser)
            close(app)
            XCTAssertFalse(app.isWaitingForUser)
            XCTAssertEqual(made.watcherCount, 0, "nobody looks")
            settle(window)
            XCTAssertEqual(made.watcherCount, 0)
        }
        app.isPanelOpen = false
        await app.shutdown()
    }

    // MARK: - What follows

    /// "Um" is a sound in English and a word in German.
    func testTheHeadStartGoesByTheLanguageOfTheHold() async throws {
        let app = try listeningApp()
        app.beginListening()
        XCTAssertEqual(app.headStart.settings.language, "en")
        app.ears.listen(for: "de")
        XCTAssertEqual(app.headStart.settings.language, "en", "this hold began in English")
        app.abandonListening()
        app.beginListening()
        XCTAssertEqual(app.headStart.settings.language, "de")
        app.abandonListening()
        app.ears.listen(for: nil)
        app.beginListening()
        XCTAssertEqual(app.headStart.settings.language, "en")
        app.abandonListening()
        await app.shutdown()
    }

    func testAShortAnswerIsSaidInTheChosenLanguage() async throws {
        final class Recorder: AVSpeechSynthesizer, @unchecked Sendable {
            var voices: [String] = [], rehearsals: [String] = []
            override func write(_ utterance: AVSpeechUtterance, toBufferCallback callback: @escaping BufferCallback) {
                rehearsals += [utterance.voice?.language ?? ""]
            }
            override func speak(_ utterance: AVSpeechUtterance) { voices += [utterance.voice?.language ?? ""] }
            override func stopSpeaking(at boundary: AVSpeechBoundary) -> Bool { true }
        }
        let recorder = Recorder()
        let speaker = Speaker(makeSynthesizer: { recorder })
        let app = try listeningApp(speaker: speaker)
        app.ears.listen(for: "de")
        XCTAssertEqual(recorder.rehearsals.last?.prefix(2), "de", "the first answer has no delay")
        speaker.enqueue("OK.")
        XCTAssertEqual(recorder.voices.last?.prefix(2), "de")
        app.ears.listen(for: nil)
        XCTAssertNil(speaker.language)
        await app.shutdown()
    }

    /// A saved language counts at launch, also for the voice.
    func testASavedLanguageIsKnownFromTheStart() async throws {
        EarChoice(language: "de").save(in: try settings())
        let app = try listeningApp()
        XCTAssertEqual(app.speaker.language?.language.languageCode?.identifier, "de")
        app.getReady()
        XCTAssertEqual(app.ears.way, .throughApple(Locale(identifier: "de-DE")))
        await app.shutdown()
    }

    // MARK: - The Mac's own ears

    /// Without this line everything compiles and works, and both menus offer nothing but Automatic. Making `Senses.live` here would touch
    /// the person's boards.
    func testTheAppHasTheMicrophonesAndLanguagesOfTheMac() throws {
        let package = (0 ..< 4).reduce(URL(filePath: #filePath)) { file, _ in file.deletingLastPathComponent() }
        let senses = try String(contentsOf: package.appending(path: "Sources/Wisp/Senses.swift"), encoding: .utf8)
        XCTAssertTrue(senses.contains("static var live: Senses { liveWithoutEarParts.with(.mac) }"))
        XCTAssertEqual(Senses().with(.mac).earParts.languages().isEmpty, SFSpeechRecognizer.supportedLocales().isEmpty)
        XCTAssertTrue(Senses().earParts.languages().isEmpty, "a test never depends on the Mac that it runs on")
    }

    /// Only asks macOS what it has. Listening begins with `check()`, which is not called.
    func testTheRecognizerIsThrownAwayWithTheLanguage() throws {
        let offered = ListeningLanguage.offeredByMac()
        guard offered.count > 1 else { throw XCTSkip("This Mac offers no choice") }
        let ears = SystemEars()
        for language in [offered[0], offered[1]] {
            ears.use(EarChoice(language: language.id))
            XCTAssertNil(ears.language, "the one before is gone")
            switch ears.way() {
            case .onThisMac(let locale), .throughApple(let locale):
                XCTAssertEqual(ListeningLanguage.name(of: locale), language.name)
                XCTAssertEqual(ears.language, locale)
            case .notAtAll, nil: XCTFail("\(language.name) is offered and does not work")
            }
            ears.use(EarChoice(microphone: .init(id: "studio", name: "Studio Mic"), language: language.id))
            XCTAssertNotNil(ears.language, "another microphone needs no other recognizer")
        }
        ears.use(EarChoice(language: "xq"))
        XCTAssertEqual(ears.way(), .notAtAll, "no other language is a substitute")
    }
}
