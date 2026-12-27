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

    private let shop = MadeUpSource.Shop()
    private var pieces = 0
    private var live: [Bool] = []

    private func feed(_ chosen: InputMicrophone?, on made: Made) -> MicrophoneFeed {
        MicrophoneFeed(
            format: AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!,
            pick: MicrophonePick(chosen: chosen?.id, microphones: made.microphones), makeSource: { [shop] in shop.make() }, onAudio: { _ in },
            onSound: { [weak self] _ in self?.pieces += 1 }, onLive: { [weak self] in self?.live += [$0] }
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

    func testLettingGoAtOnceNeverTurnsItOn() async throws {
        let made = Made([Made.builtIn, Made.studio])
        let feed = feed(Made.studio, on: made)
        feed.stop()
        feed.start()
        _ = await close(feed)
        XCTAssertEqual(shop.sources.count, 0)
        XCTAssertEqual(made.watcherCount, 0)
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
