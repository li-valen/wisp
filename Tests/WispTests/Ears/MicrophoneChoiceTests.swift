import AVFoundation
import WispCore
import XCTest
@testable import Wisp

/// Which microphone a hold listens with, and what happens when it goes. Nothing here opens a real one.
@MainActor
final class MicrophoneChoiceTests: XCTestCase {
    private typealias Made = MadeUpMicrophones

    // MARK: - The rule

    func testWithoutAChoiceItIsTheOneOfTheMac() {
        let made = Made([Made.builtIn, Made.studio], standard: Made.studio.id)
        let pick = MicrophonePick(chosen: nil, microphones: made.microphones)
        XCTAssertEqual(pick.find(), .init(device: made.number(of: Made.studio)!, isAskedFor: false))
        made.makeStandard(Made.builtIn)
        XCTAssertEqual(pick.find()?.device, made.number(of: Made.builtIn))
    }

    func testTheChosenOneIsOnlyAskedForWhenTheMacWouldTakeAnother() {
        let made = Made([Made.builtIn, Made.airPods], standard: Made.airPods.id)
        let pick = MicrophonePick(chosen: Made.builtIn.id, microphones: made.microphones)
        XCTAssertEqual(pick.find(), .init(device: made.number(of: Made.builtIn)!, isAskedFor: true))
        made.makeStandard(Made.builtIn)
        XCTAssertEqual(pick.find()?.isAskedFor, false, "macOS uses it already")
    }

    func testAnUnpluggedOneMakesWayAndComesBackByItself() {
        let made = Made([Made.builtIn, Made.studio], standard: Made.builtIn.id)
        let pick = MicrophonePick(chosen: Made.studio.id, microphones: made.microphones)
        let before = pick.find()?.device
        made.disconnect(Made.studio)
        XCTAssertEqual(pick.find(), .init(device: made.number(of: Made.builtIn)!, isAskedFor: false))
        made.connect(Made.studio)
        XCTAssertEqual(pick.find(), .init(device: made.number(of: Made.studio)!, isAskedFor: true))
        XCTAssertNotEqual(pick.find()?.device, before, "with another number, which is why the number is not kept")
    }

    func testAMacWithoutAnyMicrophoneHasNone() {
        let made = Made([])
        XCTAssertNil(MicrophonePick(chosen: nil, microphones: made.microphones).find())
        XCTAssertNil(MicrophonePick(chosen: "gone", microphones: made.microphones).find())
    }

    // MARK: - While the keys are down

    private static let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
    private let shop = MadeUpSource.Shop()
    private var pieces = 0
    private var live: [Bool] = []

    /// - Parameter patience: Long enough for a busy Mac, unless a test is about it.
    private func feed(_ chosen: InputMicrophone?, on made: Made, patience: TimeInterval = 60) -> MicrophoneFeed {
        MicrophoneFeed(
            format: Self.format, pick: MicrophonePick(chosen: chosen?.id, microphones: made.microphones), makeSource: { [shop] in shop.make() },
            patience: patience, onAudio: { _ in }, onSound: { [weak self] _ in self?.pieces += 1 }, onLive: { [weak self] in self?.live += [$0] }
        )
    }

    private func close(_ feed: MicrophoneFeed) async -> MicrophoneFeed.Report {
        await withCheckedContinuation { waiter in feed.stop { waiter.resume(returning: $0) } }
    }

    private func until(_ what: String, _ isDone: () -> Bool) async throws {
        for _ in 0 ..< 200 where !isDone() { try await Task.sleep(for: .milliseconds(10)) }
        struct Late: Error { let what: String }
        if !isDone() { throw Late(what: what) }
    }

    func testWithoutAChoiceNothingIsAskedOrWatched() async throws {
        let made = Made()
        let feed = feed(nil, on: made)
        feed.start()
        try await until("it runs") { shop.sources.first?.isRunning == true }
        XCTAssertEqual(shop.sources[0].log, ["formats", "tap as it is", "start"])
        XCTAssertEqual(made.watcherCount, 0)
        _ = await close(feed)
        XCTAssertEqual(shop.sources[0].log.last, "stop")
    }

    /// The format goes by the device, and a tap in another format than the hardware's ends the app.
    func testTheChosenOneIsSetBeforeAnythingElseAndTappedInItsOwnFormat() async throws {
        let made = Made([Made.builtIn, Made.studio])
        let feed = feed(Made.studio, on: made)
        feed.start()
        try await until("it runs") { shop.sources.first?.isRunning == true }
        XCTAssertEqual(shop.sources[0].log, ["use \(made.number(of: Made.studio)!)", "formats", "tap 48000", "start"])
        shop.sources[0].hear()
        try await until("it is heard") { pieces == 1 }
        XCTAssertEqual(live, [true])
        let report = await close(feed)
        XCTAssertTrue(report.hasAudio)
        XCTAssertNil(report.error)
        XCTAssertEqual(made.watcherCount, 0)
    }

    func testOneThatIsPulledOutInTheMiddleOfASentenceIsReplaced() async throws {
        let made = Made([Made.builtIn, Made.studio])
        let feed = feed(Made.studio, on: made)
        feed.start()
        try await until("it runs") { shop.sources.first?.isRunning == true }
        shop.sources[0].hear()
        made.disconnect(Made.studio)
        try await until("the other one runs") { shop.sources.count == 2 && shop.sources[1].isRunning }
        XCTAssertFalse(shop.sources[0].isRunning)
        XCTAssertEqual(shop.sources[1].log, ["formats", "tap as it is", "start"], "macOS's own")
        shop.sources[1].hear()
        try await until("both were heard") { pieces == 2 }
        XCTAssertEqual(live, [true, false, true])
        let report = await close(feed)
        XCTAssertNil(report.error)
    }

    /// Changing over would cost the words that are said meanwhile.
    func testNothingBetterIsTakenInTheMiddleOfASentence() async throws {
        let made = Made([Made.builtIn])
        let feed = feed(Made.studio, on: made)
        feed.start()
        try await until("it runs") { shop.sources.first?.isRunning == true }
        made.connect(Made.studio)
        made.connect(Made.airPods, isStandard: true)
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(shop.sources.count, 1)
        XCTAssertTrue(shop.sources[0].isRunning)
        _ = await close(feed)

        let next = self.feed(Made.studio, on: made)
        next.start()
        try await until("the next hold has it") { shop.sources.count == 2 && shop.sources[1].isRunning }
        XCTAssertEqual(shop.sources[1].log.first, "use \(made.number(of: Made.studio)!)")
        _ = await close(next)
    }

    func testOneThatCannotBeUsedDoesNotCostTheQuestion() async throws {
        let made = Made([Made.builtIn, Made.studio])
        shop.refusals = 1
        let feed = feed(Made.studio, on: made)
        feed.start()
        try await until("macOS's own runs") { shop.sources.count == 2 && shop.sources[1].isRunning }
        XCTAssertEqual(shop.sources[1].log, ["formats", "tap as it is", "start"])
        let report = await close(feed)
        XCTAssertNil(report.error)
    }

    func testWithoutAUsableFormatNothingIsTapped() async throws {
        let made = Made([Made.builtIn, Made.studio])
        shop.formatless = 1
        let feed = feed(Made.studio, on: made)
        feed.start()
        try await until("macOS's own runs") { shop.sources.count == 2 && shop.sources[1].isRunning }
        XCTAssertEqual(shop.sources[0].log, ["use \(made.number(of: Made.studio)!)", "formats"])
        _ = await close(feed)
    }

    // MARK: - One that starts and is of no use

    /// The engine says that all is well each time, so only the missing sound tells.
    func testOneThatStopsByItselfAgainAndAgainMakesWay() async throws {
        let made = Made([Made.builtIn, Made.studio])
        shop.quitters = 1_000
        let feed = feed(Made.studio, on: made, patience: 0.9)
        feed.start()
        try await until("macOS's own runs") { shop.sources.last.map { $0.isRunning && $0.log == ["formats", "tap as it is", "start"] } ?? false }
        XCTAssertGreaterThan(shop.sources.count, 2, "it got more than one chance")
        shop.sources.last?.hear()
        try await until("it is heard") { pieces == 1 }
        let count = shop.sources.count
        try await Task.sleep(for: .milliseconds(1_000))
        XCTAssertEqual(shop.sources.count, count, "and it stays")
        let report = await close(feed)
        XCTAssertTrue(report.hasAudio)
        XCTAssertNil(report.error)
    }

    func testOneThatStaysSilentMakesWay() async throws {
        let made = Made([Made.builtIn, Made.studio])
        let feed = feed(Made.studio, on: made, patience: 0.3)
        feed.start()
        try await until("macOS's own runs") { shop.sources.count == 2 && shop.sources[1].isRunning }
        XCTAssertFalse(shop.sources[0].isRunning)
        XCTAssertEqual(shop.sources[1].log, ["formats", "tap as it is", "start"])
        shop.sources[1].hear()
        try await until("it is heard") { pieces == 1 }
        // Another change of the engine does not bring back the one that was of no use.
        shop.sources[1].quit()
        try await until("macOS's own runs again") { shop.sources.count == 3 && shop.sources[2].isRunning }
        XCTAssertEqual(shop.sources[2].log.first, "formats")
        _ = await close(feed)

        let next = self.feed(Made.studio, on: made)
        next.start()
        try await until("the next hold tries it again") { shop.sources.count == 4 && shop.sources[3].isRunning }
        XCTAssertEqual(shop.sources[3].log.first, "use \(made.number(of: Made.studio)!)")
        _ = await close(next)
    }

    /// Headphones get another format when their microphone is turned on, which stops the engine before the first sound.
    func testOneThatStartsOverOnceIsKept() async throws {
        let made = Made([Made.builtIn, Made.airPods])
        shop.quitters = 1
        let feed = feed(Made.airPods, on: made, patience: 1.2)
        feed.start()
        try await until("it runs again") { shop.sources.count == 2 && shop.sources[1].isRunning }
        XCTAssertEqual(shop.sources[1].log.first, "use \(made.number(of: Made.airPods)!)")
        shop.sources[1].hear()
        try await until("it is heard") { pieces == 1 }
        try await Task.sleep(for: .milliseconds(1_400))
        XCTAssertEqual(shop.sources.count, 2, "it is not left for having been slow")
        XCTAssertTrue(shop.sources[1].isRunning)
        _ = await close(feed)
    }

    /// The patience of a hold that is over must not open anything.
    func testNothingIsOpenedAfterLettingGo() async throws {
        let made = Made([Made.builtIn, Made.studio])
        let feed = feed(Made.studio, on: made, patience: 0.2)
        feed.start()
        try await until("it runs") { shop.sources.first?.isRunning == true }
        let report = await close(feed)
        XCTAssertFalse(report.hasAudio)
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(shop.sources.count, 1)
    }

    /// There is no other one to try, and starting over would only cost time.
    func testTheOneOfTheMacIsNeverGivenUpOn() async throws {
        for chosen in [nil, Made.builtIn] {
            let feed = feed(chosen, on: Made([Made.builtIn, Made.studio]), patience: 0.1)
            let before = shop.sources.count
            feed.start()
            try await until("it runs") { shop.sources.count == before + 1 && shop.sources[before].isRunning }
            try await Task.sleep(for: .milliseconds(300))
            XCTAssertEqual(shop.sources.count, before + 1)
            _ = await close(feed)
        }
    }

    func testLettingGoAtOnceNeverTurnsItOn() async throws {
        let made = Made([Made.builtIn, Made.studio])
        let feed = feed(Made.studio, on: made)
        feed.stop()
        feed.start()
        _ = await close(feed)
        XCTAssertEqual(shop.sources.count, 0)
        XCTAssertEqual(made.watcherCount, 0)
    }

    // MARK: - The Mac's own ears

    /// The way from the menu to the engine. No permission is asked for: that is `check()`, which is not called.
    func testTheChosenOneReachesTheEngineOfTheApp() async throws {
        let made = Made([Made.builtIn, Made.studio])
        let ears = SystemEars(microphones: made.microphones, makeSource: { [shop] in shop.make() })
        for (chosen, first) in [(nil, "formats"), (Made.studio, "use \(made.number(of: Made.studio)!)")] as [(InputMicrophone?, String)] {
            ears.use(EarChoice(microphone: chosen.map { .init(id: $0.id, name: $0.name) }))
            let before = shop.sources.count
            let microphone = ears.microphone(format: Self.format, onAudio: { _ in }, onSound: { _ in }, onLive: { _ in })
            microphone.start()
            try await until("it runs") { shop.sources.count == before + 1 && shop.sources[before].isRunning }
            XCTAssertEqual(shop.sources[before].log.first, first)
            await withCheckedContinuation { waiter in microphone.stop { _ in waiter.resume() } }
        }
    }

    // MARK: - This Mac

    /// Only reads. It holds on any Mac, also one without a microphone.
    func testTheListOfThisMacMakesSense() {
        let mac = Microphones.mac
        let all = mac.all()
        XCTAssertEqual(Set(all.map(\.id)).count, all.count)
        for microphone in all {
            XCTAssertFalse(microphone.name.isEmpty)
            guard let device = mac.find(microphone.id) else { XCTFail("it is not found by its id"); continue }
            XCTAssertEqual(mac.id(device), microphone.id)
            XCTAssertTrue(mac.isConnected(device))
        }
        if let current = mac.current().flatMap(mac.id) { XCTAssertTrue(all.contains { $0.id == current }) }
        XCTAssertNil(mac.find("no such microphone"))
        XCTAssertFalse(mac.isConnected(900_001))
        mac.watch(.main) {}.cancel()
    }
}
