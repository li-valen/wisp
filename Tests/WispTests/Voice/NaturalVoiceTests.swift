import XCTest
@testable import Wisp

/// Getting the voice, using it and losing it, without a model, a network or a sound.
@MainActor
final class NaturalVoiceTests: XCTestCase {
    private var rigs: [VoiceRig] = []

    override func tearDown() async throws {
        rigs.forEach { $0.remove() }
        rigs = []
    }

    private func readyRig(makingLimit: Duration? = nil) async throws -> VoiceRig {
        let rig = try await VoiceRig.ready(makingLimit: makingLimit)
        rigs += [rig]
        return rig
    }

    private func newRig(problem: String? = nil, style: VoiceStyle = VoiceStyle()) throws -> VoiceRig {
        let rig = try VoiceRig(problem: problem, style: style)
        rigs += [rig]
        return rig
    }

    func testItFetchesItsFilesOnceAndIsReady() async throws {
        let rig = try await readyRig()
        XCTAssertEqual(rig.source.fetched, [VoiceRig.path])
        rig.natural.turnOff()
        XCTAssertEqual(rig.natural.status, .off)
        rig.natural.getReady()
        try await until("it is ready again") { rig.natural.status == .ready }
        XCTAssertEqual(rig.source.fetched.count, 1)
    }

    func testSentencesArePlayedInTheOrderTheyCame() async throws {
        let rig = try await readyRig()
        var isQuiet = false
        rig.natural.onQuiet = { isQuiet = true }
        ["One.", "Two.", "Three."].forEach(rig.natural.speak)
        try await until("all are made") { rig.output.waiting.count == 3 }
        XCTAssertEqual(rig.voice.said, ["One.", "Two.", "Three."])
        XCTAssertEqual(rig.output.waiting, rig.output.waiting.sorted())
        rig.output.finishNext()
        XCTAssertTrue(rig.natural.isSpeaking)
        rig.output.finishAll()
        XCTAssertFalse(rig.natural.isSpeaking)
        XCTAssertTrue(isQuiet)
    }

    func testStopForgetsWhatIsBeingMade() async throws {
        let rig = try await readyRig()
        rig.voice.when("One.", .hang)
        rig.natural.speak("One.")
        rig.natural.speak("Two.")
        try await until("the first is being made") { rig.voice.said == ["One."] }
        rig.natural.stop()
        XCTAssertFalse(rig.natural.isSpeaking)
        rig.natural.speak("Three.")
        try await until("the next answer is made") { rig.output.waiting.count == 1 }
        XCTAssertEqual(rig.voice.said, ["One.", "Three."])
    }

    func testASentenceThatFailsIsHandedBackWithTheRest() async throws {
        let rig = try await readyRig()
        var returned: [String] = []
        rig.natural.onHandedBack = { returned += $0 }
        rig.voice.when("Two.", .fail)
        ["One.", "Two.", "Three."].forEach(rig.natural.speak)
        try await until("it gave them back") { !returned.isEmpty }
        XCTAssertEqual(returned, ["Two.", "Three."])
        XCTAssertTrue(rig.natural.isSpeaking, "The first is still heard")
        XCTAssertEqual(rig.natural.status, .ready, "One failure does not end the voice")
    }

    func testAVoiceThatKeepsFailingIsLeftAlone() async throws {
        let rig = try await readyRig()
        rig.voice.when("No.", .silence)
        for count in 1...3 {
            rig.natural.speak("No.")
            try await until("attempt \(count) failed") { !rig.natural.isSpeaking }
        }
        guard case .failed = rig.natural.status else { return XCTFail("It is \(rig.natural.status)") }
    }

    /// The Mac is hot or busy, which passes. Nothing is broken, so nobody has to click anything.
    func testAVoiceThatIsTooSlowRestsAndComesBackByItself() async throws {
        let start = ContinuousClock.now
        var later = Duration.zero
        let rig = try await VoiceRig.ready(makingLimit: .milliseconds(50), now: { start + later })
        rigs += [rig]
        var returned: [String] = []
        rig.natural.onHandedBack = { returned += $0 }
        rig.voice.when("One.", .hang)
        let english = Locale(identifier: "en_US")
        func beSlow() async throws {
            let count = returned.count
            XCTAssertTrue(rig.natural.canSpeak("Hi.", in: english))
            rig.natural.speak("One.")
            try await until("it was handed back") { returned.count == count + 1 }
        }
        for _ in 1...3 { try await beSlow() }
        XCTAssertFalse(rig.natural.canSpeak("Hi.", in: english), "The next answers do not wait for it")
        XCTAssertEqual(rig.natural.status, .ready)
        let sounds = rig.output.log.count
        rig.natural.expectSpeech()
        XCTAssertEqual(rig.output.log.count, sounds, "The sound stays off meanwhile")
        later = .seconds(9 * 60)
        XCTAssertFalse(rig.natural.canSpeak("Hi.", in: english))
        later = .seconds(10 * 60)
        try await beSlow()
        XCTAssertFalse(rig.natural.canSpeak("Hi.", in: english), "Still slow, so one try was enough")
        later = .seconds(20 * 60)
        XCTAssertTrue(rig.natural.canSpeak("Hi.", in: english))
        rig.natural.speak("Hi.")
        try await until("it speaks again") { rig.output.waiting.count == 1 }
        for _ in 1...2 { try await beSlow() }
        XCTAssertTrue(rig.natural.canSpeak("Hi.", in: english), "It counts from zero again")
    }

    func testABrokenVoiceCanBeTriedAgain() async throws {
        let rig = try await readyRig()
        rig.voice.when("No.", .fail)
        for count in 1...3 {
            rig.natural.speak("No.")
            try await until("attempt \(count) failed") { !rig.natural.isSpeaking }
        }
        XCTAssertFalse(rig.natural.canSpeak("Hi.", in: Locale(identifier: "en_US")))
        rig.natural.tryAgain()
        try await until("it is ready again") { rig.natural.status == .ready }
    }

    func testNothingIsLostWhenThereIsNoWayToPlay() async throws {
        let rig = try await readyRig()
        var returned: [String] = []
        rig.natural.onHandedBack = { returned += $0 }
        rig.natural.speak("One.")
        rig.natural.speak("Two.")
        try await until("both are made") { rig.output.waiting.count == 2 }
        rig.output.onFailure?(FakeVoice.Failure())
        XCTAssertEqual(returned, ["One.", "Two."])
        XCTAssertFalse(rig.natural.isSpeaking)
        XCTAssertEqual(rig.natural.status, .ready, "The next answer tries again")
    }

    func testAMacThatCannotRunItFetchesNothing() async throws {
        let rig = try newRig(problem: "Too old.")
        rig.natural.getReady()
        XCTAssertEqual(rig.natural.status, .unsupported("Too old."))
        XCTAssertEqual(rig.source.fetched, [])
    }

    func testTheMacVoiceFetchesNothingUntilAnotherIsChosen() async throws {
        let rig = try newRig(style: VoiceStyle(name: nil))
        rig.natural.getReady()
        XCTAssertEqual(rig.natural.status, .off)
        rig.natural.use(VoiceStyle(name: .bella, speed: 1.1))
        try await until("it is ready") { rig.natural.status == .ready }
        XCTAssertEqual(VoiceStyle(from: rig.defaults), VoiceStyle(name: .bella, speed: 1.1))
    }

    func testABrokenVoiceIsReportedAndCheckedAgainOnRequest() async throws {
        let rig = try newRig()
        rig.voice.breakLoading()
        rig.natural.getReady()
        try await until("it failed") { if case .failed = rig.natural.status { true } else { false } }
        rig.voice.breakLoading(false)
        rig.natural.tryAgain()
        try await until("it is ready") { rig.natural.status == .ready }
    }

    func testAfterTwoCrashesWhileLoadingItIsLeftAlone() async throws {
        let rig = try newRig()
        try FileManager.default.createDirectory(at: rig.folder, withIntermediateDirectories: true)
        let crashes = LoadGuard(folder: rig.folder)
        try crashes.loadingStarts()
        XCTAssertTrue(crashes.allowsLoading)
        try crashes.loadingStarts()
        rig.natural.getReady()
        guard case .failed = rig.natural.status else { return XCTFail("It is \(rig.natural.status)") }
        XCTAssertEqual(rig.source.fetched, [])
        rig.natural.tryAgain()
        try await until("the person can still turn it on") { rig.natural.status == .ready }
        XCTAssertTrue(crashes.allowsLoading)
    }

    func testItOnlySpeaksEnglish() async throws {
        let rig = try await readyRig()
        let english = Locale(identifier: "en_GB")
        for text in ["Hi.", "Voilà, José.", "α ≤ π, x² → ∞ ✓ 🙂", "It’s 20 °C."] { XCTAssertTrue(rig.natural.canSpeak(text, in: english), text) }
        for text in ["Say 你好.", "Это да.", "こんにちは"] { XCTAssertFalse(rig.natural.canSpeak(text, in: english), text) }
        XCTAssertFalse(rig.natural.canSpeak("Bonjour.", in: Locale(identifier: "fr_FR")))
    }

    func testSupportedSystems() {
        func problem(_ major: Int, _ minor: Int) -> String? {
            VoiceSupport.problem(
                on: OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: 0), isAppleSilicon: true)
        }
        XCTAssertNotNil(problem(14, 7))
        XCTAssertNil(problem(15, 0))
        XCTAssertNil(problem(26, 3))
        XCTAssertNotNil(problem(26, 4))
        XCTAssertNotNil(problem(26, 5))
        XCTAssertNil(problem(26, 6))
        XCTAssertNil(problem(27, 0))
        XCTAssertNotNil(VoiceSupport.problem(isAppleSilicon: false))
    }

    func testSettingsStayWithinTheirLimits() {
        XCTAssertEqual(VoiceStyle(speed: 9).speed, VoiceStyle.speeds.upperBound)
        XCTAssertEqual(VoiceStyle(speed: 0).speed, VoiceStyle.speeds.lowerBound)
        XCTAssertEqual(VoiceStyle(speed: .nan).speed, VoiceStyle.standardSpeed)
        XCTAssertEqual(VoiceStyle(), VoiceStyle(name: .heart, speed: 1.15))
        XCTAssertEqual(VoiceStyle(speed: 1).macRate, 0.5)
        XCTAssertGreaterThan(VoiceStyle(speed: 1.2).macRate, 0.5)
        XCTAssertLessThan(VoiceStyle(speed: 0.8).macRate, 0.5)
    }
}
