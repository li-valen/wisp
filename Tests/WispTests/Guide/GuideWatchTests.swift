import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// How a guide notices that a step is done, with made-up clicks and a made-up app. What the signs mean is in StepProofTests.
@MainActor
final class GuideWatchTests: XCTestCase {
    private static let save = CGRect(x: 100, y: 200, width: 80, height: 24), field = CGRect(x: 100, y: 300, width: 200, height: 24)
    private static let app = WispHandsCore.FrontApp(name: "Cutter", bundleID: "com.example.cutter", window: "Beach", pid: 100, windowNumber: 7)

    private var hears: ((OutsideClick) -> Void)?
    private var isDown = false, isInAnotherApp = false, hurries = 0, dragged: [CGPoint] = [], changed: ContinuousClock.Instant?, touched: ContinuousClock.Instant?
    private var list = GuideWatchTests.list()
    private var reads = 0, listening: [Bool] = [], news: [GuideWatch.News] = []
    private lazy var watch: GuideWatch = {
        let watch = GuideWatch(GuideSenses(
            follow: { [unowned self] in hears = $0; return "clicks" }, unfollow: { [unowned self] _ in hears = nil }, isButtonDown: { [unowned self] in isDown },
            isOfAnother: { [unowned self] _, app in isInAnotherApp && app == 100 },
            listen: { [unowned self] in listening += [$0] }, lastChange: { [unowned self] in changed },
            controls: { [unowned self] in
                reads += 1
                return list
            },
            person: { [unowned self] in
                let since = touched.map { $0.duration(to: .now) } ?? .seconds(1_000_000)
                return Person(quiet: { since }, sinceInput: { since }, sinceScroll: { .seconds(1_000_000) }, sinceSwitch: { since }, clipboard: { 0 })
            }, isMenuBar: { $0.y > 960 }, mainHeight: { 1000 }
        ))
        watch.onNews = { [unowned self] in news += [$0] }
        watch.onHurry = { [unowned self] in hurries += 1 }
        watch.onDrag = { [unowned self] in dragged = [$0, $1] }
        return watch
    }()

    private static func list(_ others: [ScreenElement] = [], hasSave: Bool = true, name: String? = nil, isInField: Bool = false, app: WispHandsCore.FrontApp? = nil) -> ElementList {
        let button = ScreenElement(id: ElementID(1), kind: .button, name: "Save", frame: save)
        let text = ScreenElement(id: ElementID(2), kind: .field, name: "Name", value: name, states: isInField ? [.focused] : [], frame: field)
        return ElementList(app: app ?? Self.app, elements: (hasSave ? [button] : []) + [text] + others)
    }

    private func begin(_ ends: [GuideEnd], on kind: ElementKind = .button, _ name: String = "Save", at place: CGRect? = nil) async throws {
        watch.begin(StepProof.Step(ends: ends, control: NamedControl(kind, name), place: place ?? Self.save, before: list))
        try await Task.sleep(for: GuideWatch.Pace.tooSoon + .milliseconds(20))
    }

    private func press(_ place: CGPoint, isDown: Bool, count: Int = 1, isRight: Bool = false) {
        (self.isDown, touched) = (isDown, .now)
        hears?(OutsideClick(isDown: isDown, place: CGPoint(x: place.x, y: 1000 - place.y), count: count, isRight: isRight))
    }
    private func click(_ place: CGRect, count: Int = 1) {
        press(CGPoint(x: place.midX, y: place.midY), isDown: true, count: count)
        press(CGPoint(x: place.midX, y: place.midY), isDown: false, count: count)
    }
    private func change(_ list: ElementList) { (self.list, changed, touched) = (list, .now, .now) }

    private func eventually(_ what: String, _ isDone: () -> Bool) async throws {
        for _ in 0 ..< 400 where !isDone() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(isDone(), what)
    }

    func testAClickOnTheMarkedThingIsEnough() async throws {
        try await begin([.click])
        press(CGPoint(x: 120, y: 210), isDown: true)
        XCTAssertEqual(news, [], "They may still slide off it")
        press(CGPoint(x: 120, y: 210), isDown: false)
        XCTAssertEqual(news, [.done])
        XCTAssertEqual(reads, 0, "Nobody has to look for that")
        click(Self.save)
        XCTAssertEqual(news, [.done], "It is told once")
    }

    func testAMenuIsOpenBeforeTheButtonIsUp() async throws {
        try await begin([.click], on: .button, "File", at: CGRect(x: 100, y: 4, width: 40, height: 22))
        press(CGPoint(x: 120, y: 15), isDown: true)
        XCTAssertEqual(news, [.done])
    }

    func testAButtonThatNobodyHeardGoUpIsLookedAt() async throws {
        try await begin([.click])
        press(CGPoint(x: 120, y: 210), isDown: true)
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(news, [])
        isDown = false
        try await eventually("it was let go") { self.news == [.done] }
    }

    func testAClickRightAfterTheRingCameWasMeantForSomethingElse() async throws {
        watch.begin(StepProof.Step(ends: [.click], control: NamedControl(.button, "Save"), place: Self.save, before: list))
        click(Self.save)
        XCTAssertEqual(news, [])
    }

    func testAClickInAnotherAppIsNone() async throws {
        try await begin([.click])
        isInAnotherApp = true
        click(Self.save)
        XCTAssertEqual(news, [])
        XCTAssertEqual(watch.signs, [])
    }

    func testClicksBetweenTwoStepsAreKeptUntilTheNextOne() async throws {
        try await begin([.click])
        click(Self.save)
        XCTAssertEqual(watch.hurried, [], "That was the step")
        press(CGPoint(x: 120, y: 210), isDown: true, count: 2)
        XCTAssertEqual(watch.hurried, [], "Only the second half of a double click")
        click(Self.field)
        XCTAssertEqual(hurries, 1)
        XCTAssertTrue(watch.hasHurried(to: Self.field))
        XCTAssertFalse(watch.hasHurried(to: Self.save))
        try await begin([.click])
        XCTAssertFalse(watch.hasHurried(to: Self.field))
    }

    func testAClickBesideItIsLookedAtAndNothingIsSaid() async throws {
        try await begin([.click])
        click(CGRect(x: 600, y: 600, width: 10, height: 10))
        try await eventually("it has looked") { self.reads == 1 }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(news, [])
    }

    func testWhatWasLetGoSomewhereElseIsNoClick() async throws {
        try await begin([.click])
        press(CGPoint(x: 120, y: 210), isDown: true)
        press(CGPoint(x: 420, y: 210), isDown: false)
        XCTAssertEqual(news, [])
        XCTAssertEqual(watch.signs, [.drag(from: CGPoint(x: 120, y: 210), to: CGPoint(x: 420, y: 210))])
        XCTAssertEqual(dragged, [CGPoint(x: 120, y: 790), CGPoint(x: 420, y: 790)])
    }

    /// With a key, or because the app has done it.
    func testSomethingThatHasComeIsNoticedWithoutAClick() async throws {
        try await begin([.click, .see("Export")])
        watch.tick()
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(reads, 0, "Nothing has changed")
        change(Self.list([ScreenElement(id: ElementID(3), kind: .button, name: "Export", frame: CGRect(x: 0, y: 0, width: 50, height: 20))]))
        watch.tick()
        try await eventually("it was seen") { self.news == [.done] }
    }

    func testNobodyLooksWhileNothingHappens() async throws {
        try await begin([.click, .see("Export")])
        for _ in 0 ..< 60 { watch.tick() }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(reads, 0)
        // An app that changes all the time by itself, and somebody who rests.
        changed = .now
        watch.tick()
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(reads, 0)
        XCTAssertEqual(news, [])
    }

    func testAFieldIsDoneOnceTheyRest() async throws {
        try await begin([.type], on: .field, "Name", at: Self.field)
        change(Self.list(name: "Wav", isInField: true))
        watch.tick()
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(news, [], "They are still typing")
        change(Self.list(name: "Waves", isInField: true))
        watch.tick()
        try await Task.sleep(for: .milliseconds(1200))
        XCTAssertEqual(news, [])
        try await eventually("they have rested") { self.news == [.done] }
    }

    func testAFieldIsDoneWhenTheyLeaveIt() async throws {
        try await begin([.type], on: .field, "Name", at: Self.field)
        change(Self.list(name: "Waves", isInField: true))
        watch.tick()
        try await eventually("it has looked") { self.reads == 1 }
        change(Self.list(name: "Waves"))
        watch.tick()
        try await eventually("it was left") { self.news == [.done] }
    }

    func testWhoeverIsSomewhereElseIsLeftAloneUntilTheyRest() async throws {
        try await begin([.click])
        list = Self.list(hasSave: false)
        click(CGRect(x: 600, y: 600, width: 10, height: 10))
        try await eventually("it has looked") { self.reads == 1 }
        XCTAssertEqual(news, [])
        try await eventually("their hands rest") { self.news == [.astray] }
        XCTAssertGreaterThan(try XCTUnwrap(touched).duration(to: .now), .milliseconds(1450))
    }

    func testAnotherAppInFrontIsNoWrongTurn() async throws {
        try await begin([.click])
        change(Self.list(hasSave: false, app: .init(name: "Messages", bundleID: "com.apple.MobileSMS", window: "Anna", pid: 200, windowNumber: 8)))
        watch.tick()
        try await Task.sleep(for: .milliseconds(1800))
        XCTAssertEqual(news, [])
    }

    /// Only a picture can tell, and each try is asked about once.
    func testEachTryByHandIsToldOnce() async throws {
        try await begin([.hand])
        for count in 1 ... 2 {
            press(CGPoint(x: 120, y: 210), isDown: true)
            press(CGPoint(x: 300, y: 210), isDown: false)
            try await eventually("try \(count)") { self.news.count == count }
            change(list)
            watch.tick()
            try await Task.sleep(for: .milliseconds(200))
            XCTAssertEqual(news.count, count)
        }
        XCTAssertEqual(news, [.triedByHand, .triedByHand])
    }

    func testNothingIsHeardAfterTheEnd() async throws {
        try await begin([.click])
        XCTAssertNotNil(hears)
        watch.end()
        XCTAssertNil(hears)
        try await eventually("it does not listen any more") { self.listening == [true, false] }
    }
}
