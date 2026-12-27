import CoreGraphics
import LiveWatchCore
import LiveWatchFakes
import WispHandsCore
import XCTest

/// Whether `EarlyCheck` is worth having: what it takes off the wait for a question, and off a harmless click. Simulated: the
/// app answers after a set time, and the guess is right, which is the best case. Run it with `scripts/bench.sh`.
final class EarlyCheckBench: XCTestCase {
    private static let command = HandCommand.click(.element(ElementID(1)))
    private static let appTimes: [Duration] = [.milliseconds(1), .milliseconds(10), .milliseconds(50), .milliseconds(250)]

    override func setUpWithError() throws { try BenchMeter.skipUnlessAsked() }

    /// The part that is ours: no app is asked.
    func testDecidingWhetherToAsk() {
        let dialogs = ["", String(repeating: "This message is sent to everybody on the list. ", count: 6)]
        for dialog in dialogs {
            let context = ActionContext(app: SleepyListing.app, kind: .button, name: "Send", dialog: dialog)
            let times = BenchMeter.times(1_000) { _ = RiskJudge.risk(of: HandStep(Self.command), in: context, typed: "") }
            BenchMeter.report("RiskJudge, dialog of \(dialog.count) characters", times.text("ms", digits: 3))
        }
        let elements = (1...80).map {
            ScreenElement(id: ElementID($0), kind: .button, name: "Message number \($0)", frame: .zero)
        }
        let list = ElementList(app: nil, elements: elements)
        let times = BenchMeter.times(1_000) { _ = FirstClickGuess.command(for: "Reply to message number seven", in: list) }
        BenchMeter.report("the guess, 80 elements", times.text("ms", digits: 3))
    }

    /// From the end of Claude's line to the moment the question can be shown, in the order of HANDS.md's loop.
    func testTimeToTheQuestion() async throws {
        for appTime in Self.appTimes {
            for isEarly in [false, true] {
                let times = try await trials { listing, screens in
                    let aim = try await listing.aim(Self.command, on: screens)
                    XCTAssertEqual(RiskJudge.risk(of: HandStep(Self.command), in: aim.context, typed: ""), .send)
                } on: { try await Self.scene(appTime, isEarly: isEarly, name: "Send") }
                BenchMeter.report(label("line to question", appTime, isEarly), times.text("ms"))
            }
        }
    }

    /// From the end of Claude's line to the click: aim, fly, aim again. The second look is always a real one.
    func testTimeToAHarmlessClick() async throws {
        for appTime in Self.appTimes {
            for isEarly in [false, true] {
                let times = try await trials { listing, screens in
                    _ = try await listing.aim(Self.command, on: screens)
                    try await Task.sleep(for: HandsTiming.flight)
                    _ = try await listing.aim(Self.command, on: screens)
                } on: { try await Self.scene(appTime, isEarly: isEarly, name: "Send") }
                BenchMeter.report(label("line to click", appTime, isEarly), times.text("ms"))
            }
        }
    }

    #if CHANGE_WATCH
    /// A message that is about to be sent has a cursor blinking in it. That is a change like any other until it has been
    /// watched for three seconds. Runs on a clock of its own.
    func testWithABlinkingCursor() async throws {
        for blinks in [false, true] {
            for watched in [1, 2, 3, 4] {
                let isUsed = try await isEarlyLookUsed(watchedFor: .seconds(watched), blinks: blinks)
                BenchMeter.report(
                    "\(blinks ? "a cursor blinks" : "nothing moves"), watched for \(watched) s before the question",
                    isUsed ? "the early look is used" : "the early look is thrown away"
                )
            }
        }
    }

    private func isEarlyLookUsed(watchedFor watched: Duration, blinks: Bool) async throws -> Bool {
        let (clock, feed, log) = (VirtualClock(), FakeFeed(), CallLog())
        let page = GrayImage.speckled()
        let withCursor = page.painting(PixelRect(x: 60, y: 120, width: 1, height: 10), shade: 0)
        let changes = ChangeWatch(frames: feed, comparing: PictureDiff(), clock: clock)
        feed.show(page, at: clock.now)
        await changes.begin()
        let list = try await SleepyListing(name: "Send", duration: .zero).read()
        let check = EarlyCheck(
            listing: FakeListing(log: log, list: list), frames: feed, changes: changes, clock: clock, risk: { _, _ in nil }
        )
        let screens = feed.displays.map { $0.numbered(1) }
        let look = ScreenLook(pictures: [], screens: screens, list: list)
        // Claude's first line comes 1.2 s after the question.
        let (step, answer) = (Duration.milliseconds(100), watched + .milliseconds(1_200))
        for tick in 1... where step * tick <= answer {
            await clock.advance(by: step)
            if blinks, tick % 5 == 0 { feed.show(tick % 10 == 0 ? page : withCursor, at: clock.now) }
            if step * tick == watched {
                await check.prepare(for: HandsTurn(number: 1, request: "Send the email", look: look))
            }
            if step * tick == answer { break }
        }
        _ = try await check.aim(Self.command, on: screens)
        return log.all.count == 1
    }
    #endif

    private func label(_ what: String, _ appTime: Duration, _ isEarly: Bool) -> String {
        "\(what), a look takes \(Int(appTime.milliseconds)) ms, \(isEarly ? "with" : "without") EarlyCheck"
    }

    private func trials(
        _ work: (any ElementListing, [ScreenFrame]) async throws -> Void,
        on scene: () async throws -> (listing: any ElementListing, screens: [ScreenFrame])
    ) async throws -> BenchNumbers {
        var times: [Double] = []
        for _ in 0..<20 {
            let (listing, screens) = try await scene()
            let start = ContinuousClock.now
            try await work(listing, screens)
            times.append(start.duration(to: .now).milliseconds)
        }
        return BenchNumbers(times)
    }

    private static func scene(
        _ appTime: Duration, isEarly: Bool, name: String
    ) async throws -> (listing: any ElementListing, screens: [ScreenFrame]) {
        let display = LiveDisplay.madeUp()
        let listing = SleepyListing(name: name, duration: appTime)
        let screens = [display.numbered(1)]
        guard isEarly else { return (listing, screens) }
        let check = EarlyCheck(
            listing: listing, frames: FakeFeed(displays: [display]), changes: FakeChanges(),
            risk: { RiskJudge.risk(of: $0, in: $1, typed: "") }
        )
        let look = ScreenLook(pictures: [], screens: screens, list: try await listing.read())
        await check.prepare(for: HandsTurn(number: 1, request: "Send the email", look: look))
        try await Task.sleep(for: appTime + .milliseconds(20))  // Claude takes longer than that to write its first line
        return (check, screens)
    }
}

/// One button in an app that takes its time to answer.
private struct SleepyListing: ElementListing {
    static let app = FrontApp(name: "Mail", bundleID: "com.apple.mail", window: "New Message")

    let name: String
    let duration: Duration
    private let frame = CGRect(x: 120, y: 30, width: 60, height: 20)

    init(name: String, duration: Duration) {
        self.name = name
        self.duration = duration
    }

    func begin() async {}

    func read() async throws -> ElementList {
        let button = ScreenElement(id: ElementID(1), kind: .button, name: name, frame: frame)
        return ElementList(app: Self.app, elements: [button])
    }

    func aim(_ command: HandCommand, on screens: [ScreenFrame]) async throws -> Aim {
        try await Task.sleep(until: .now + duration, tolerance: .zero, clock: .continuous)
        return Aim(
            point: CGPoint(x: frame.midX, y: frame.midY), label: name,
            context: ActionContext(app: Self.app, kind: .button, name: name)
        )
    }
}
