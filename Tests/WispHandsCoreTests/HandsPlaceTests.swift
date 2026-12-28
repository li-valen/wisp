import CoreGraphics
import WispHandsFakes
import XCTest
@testable import WispHandsCore

/// Where a task works on after a step that may have brought something up, on made-up scenes with a made-up time.
@MainActor
final class HandsPlaceTests: XCTestCase {
    /// Three apps with a window each. The task works in Mail.
    private final class Scene: ElementListing, HandsActing, @unchecked Sendable {
        private let lock = NSRecursiveLock()
        private let start = ContinuousClock.now
        private var time: Duration = .zero
        private var front: FrontApp?
        private var focused: [Int32: Int] = [1: 10, 2: 20, 3: 30]
        private var place: FrontApp?
        private var left: [Int32: Duration] = [:]
        private var input: Duration?, change: Duration?
        private var returns: [Int32] = []

        init(front: FrontApp) { self.front = front }

        // What happens.

        func at(_ seconds: Double) { lock.withLock { time = .milliseconds(Int(seconds * 1000)) } }
        func types() { lock.withLock { input = time } }
        func clicks() { lock.withLock { (input, change) = (time, time) } }
        func names(_ window: Int, in app: FrontApp) { lock.withLock { focused[app.pid ?? 0] = window } }
        func bring(_ app: FrontApp?) {
            lock.withLock {
                if let old = front?.pid { left[old] = time }
                front = app
            }
        }

        // What the loop sees of it.

        var now: ContinuousClock.Instant { lock.withLock { start + time } }
        var gaveBack: [Int32] { lock.withLock { returns } }
        var frontPid: Int32? { lock.withLock { front?.pid } }
        var person: Person {
            let since = { @Sendable [self] (moment: Duration?) in moment.map { time - $0 } ?? .seconds(1_000_000) }
            return Person(
                quiet: { .zero }, sinceInput: { [self] in lock.withLock { since(input) } }, sinceScroll: { .zero },
                sinceSwitch: { [self] in lock.withLock { since(change) } }, clipboard: { 0 }
            )
        }

        func begin() {}
        func read() async -> ElementList { ElementList(app: await workplace(), elements: []) }
        func aim(_ command: HandCommand, on screens: [ScreenFrame]) -> Aim { Aim() }
        func perform(_ command: HandCommand, aim: Aim, through gate: InputGate) -> HandsEffect { .done }
        func giveFront(to app: FrontApp) {
            lock.withLock { returns += [app.pid ?? 0] }
            bring(app)
        }

        // Async, or a call from here would get the protocol's own version.
        func inFront() async -> FrontApp? { lock.withLock { front } }
        func workplace() async -> FrontApp? { lock.withLock { place } }
        func work(in app: FrontApp?) async {
            lock.withLock {
                place = app.map { app in
                    FrontApp(name: app.name, bundleID: app.bundleID, pid: app.pid, windowNumber: app.windowNumber ?? focused[app.pid ?? 0])
                }
            }
        }
        func namedWindow() async -> Int? { lock.withLock { focused[place?.pid ?? 0] } }
        func hasVisited(since moment: ContinuousClock.Instant) async -> Bool {
            lock.withLock { front?.pid == place?.pid || left[place?.pid ?? 0].map { start + $0 >= moment } ?? false }
        }
    }

    private let mail = FrontApp(name: "Mail", bundleID: "com.apple.mail", pid: 1, windowNumber: 10)
    private let pages = FrontApp(name: "Pages", bundleID: "com.apple.iWork.Pages", pid: 2)
    private let safari = FrontApp(name: "Safari", bundleID: "com.apple.Safari", pid: 3)

    private struct End: Equatable {
        let app: Int32?
        let window: Int?
        var front: Int32?
        var gaveBack: [Int32] = []
        var needsLook = false
    }

    /// A click in Mail, and what happens after it.
    /// - Parameter theirs: Another window of Mail that they use, or did before.
    private func end(front: FrontApp, theirs: Int? = nil, _ happens: (Scene, StepRunner) async -> Void) async -> End {
        let scene = Scene(front: front), kit = LoopKit()
        let stop = TaskStop(gate: InputGate(poster: kit.poster))
        let parts = HandsParts(
            brain: ScriptedBrain([]), pictures: FakePictures(log: kit.log), listing: scene, hands: scene, settling: InstantSettling(log: kit.log),
            watcher: kit.watcher, stage: kit.stage, poster: kit.poster, person: scene.person
        )
        let runner = StepRunner(
            parts: parts, settings: HandsSettings(), limits: HandsLimits(answer: .seconds(1)), stop: stop, clock: TaskClock(limit: .seconds(60), stop: stop),
            now: { scene.now }
        )
        await scene.work(in: mail)
        runner.begin(on: ScreenLook(pictures: [], screens: [], list: await scene.read()))
        if let theirs { scene.names(theirs, in: mail) }
        await runner.noteBegun(before: .click(.element(ElementID(1))), isBehind: theirs != nil || front.pid != mail.pid)
        await happens(scene, runner)
        return End(
            app: runner.view?.pid, window: runner.view?.windowNumber, front: scene.frontPid, gaveBack: scene.gaveBack, needsLook: runner.needsLook
        )
    }

    // MARK: - Another app

    func testALinkThatTheyWatchMovesTheTaskThere() async {
        let end = await end(front: mail) { scene, runner in
            scene.at(0.3); scene.bring(safari)
            scene.at(0.6); await runner.follow()
            scene.at(2); await runner.follow()
        }
        XCTAssertEqual(end, End(app: 3, window: 30, front: 3))
    }

    func testALinkFromBehindGivesThemTheirAppBackAlsoWhileTheyType() async {
        let end = await end(front: pages) { scene, runner in
            scene.types()
            scene.at(0.3); scene.bring(safari)
            scene.at(0.5); scene.types()
            scene.at(0.6); await runner.follow()
            scene.at(2); scene.types(); await runner.follow()
        }
        XCTAssertEqual(end, End(app: 3, window: 30, front: 2, gaveBack: [2]))
    }

    /// A browser needs longer than a step waits.
    func testALinkThatComesAfterTheScreenHadSettledCountsAsWell() async {
        let end = await end(front: pages) { scene, runner in
            scene.at(0.6); await runner.follow()
            scene.at(0.9); scene.bring(safari); scene.types()
            scene.at(1.5); await runner.follow()
        }
        XCTAssertEqual(end, End(app: 3, window: 30, front: 2, gaveBack: [2]))
    }

    func testAnAppThatTheyWentToThemselvesIsLeftAloneAndClaudeLooks() async {
        let end = await end(front: pages) { scene, runner in
            scene.at(0.2); scene.clicks(); scene.bring(safari)
            scene.at(0.6); await runner.follow()
        }
        XCTAssertEqual(end, End(app: 1, window: 10, front: 3, needsLook: true))
    }

    func testWhatComesUpDuringAWaitIsLookedAtFirst() async {
        let end = await end(front: mail) { scene, runner in
            scene.at(0.6); await runner.follow()
            scene.at(5); scene.bring(safari)
            scene.at(10); await runner.follow(isWait: true)
        }
        XCTAssertEqual(end, End(app: 3, window: 30, front: 3, needsLook: true))
    }

    /// As while an app quits.
    func testNobodyKnowingWhatIsInFrontChangesNothing() async {
        let end = await end(front: mail) { scene, runner in
            scene.at(0.3); scene.bring(nil)
            scene.at(0.6); await runner.follow()
        }
        XCTAssertEqual(end, End(app: 1, window: 10))
    }

    // MARK: - Another window of the same app

    func testADialogBehindIsTakenWhileTheyType() async {
        let end = await end(front: pages) { scene, runner in
            scene.at(0.2); scene.names(11, in: mail); scene.types()
            scene.at(0.6); await runner.follow()
        }
        XCTAssertEqual(end, End(app: 1, window: 11, front: 2))
    }

    func testALateDialogBehindIsTaken() async {
        let end = await end(front: pages) { scene, runner in
            scene.at(0.6); await runner.follow()
            scene.at(0.9); scene.names(11, in: mail); scene.types()
            scene.at(1.5); await runner.follow()
        }
        XCTAssertEqual(end, End(app: 1, window: 11, front: 2))
    }

    /// The moment in which the app was in front must not count as a visit of theirs.
    func testAnAppThatComesForwardWithADialogGoesBack() async {
        let end = await end(front: pages) { scene, runner in
            scene.at(0.2); scene.names(11, in: mail); scene.bring(mail); scene.types()
            scene.at(0.6); await runner.follow()
            scene.at(2); scene.types(); await runner.follow()
        }
        XCTAssertEqual(end, End(app: 1, window: 11, front: 2, gaveBack: [2]))
    }

    func testAWindowThatTheyUsedInBetweenIsNotTaken() async {
        let end = await end(front: pages) { scene, runner in
            scene.at(0.6); await runner.follow()
            scene.at(1); scene.clicks(); scene.bring(mail); scene.names(12, in: mail)
            scene.at(2); scene.types()
            scene.at(3); scene.clicks(); scene.bring(pages)
            scene.at(4); await runner.follow()
        }
        XCTAssertEqual(end, End(app: 1, window: 10, front: 2))
    }

    func testADialogInFrontIsTakenAndAWindowTheyClickIsNot() async {
        let dialog = await end(front: mail) { scene, runner in
            scene.at(0.3); scene.names(11, in: mail)
            scene.at(0.6); await runner.follow()
        }
        XCTAssertEqual(dialog, End(app: 1, window: 11, front: 1))
        let theirs = await end(front: mail) { scene, runner in
            scene.at(0.3); scene.clicks(); scene.names(12, in: mail)
            scene.at(0.6); await runner.follow()
        }
        XCTAssertEqual(theirs, End(app: 1, window: 10, front: 1))
    }

    /// The app names it all the time. That says nothing about what the step has brought up.
    func testTheirOwnWindowOfTheAppIsNotTaken() async {
        for front in [mail, pages] {
            let end = await end(front: front, theirs: 12) { scene, runner in
                scene.at(0.6); await runner.follow()
                scene.at(2); await runner.follow()
            }
            XCTAssertEqual(end, End(app: 1, window: 10, front: front.pid))
        }
    }

    /// A link in the window of the task opens Safari, while they write in another window of Mail.
    func testTheirOwnWindowOfTheAppGetsTheFrontBack() async {
        let end = await end(front: mail, theirs: 12) { scene, runner in
            scene.types()
            scene.at(0.3); scene.bring(safari)
            scene.at(0.6); await runner.follow()
        }
        XCTAssertEqual(end, End(app: 3, window: 30, front: 1, gaveBack: [1]))
    }

    func testADialogOverTheirOwnWindowOfTheAppIsTaken() async {
        let end = await end(front: mail, theirs: 12) { scene, runner in
            scene.at(0.6); await runner.follow()
            scene.at(0.8); scene.names(11, in: mail)
            scene.at(2); await runner.follow()
        }
        XCTAssertEqual(end, End(app: 1, window: 11, front: 1))
    }

    // MARK: - Opening

    /// They have gone on before Wisp opened something: it stays the app of the task, and they keep theirs.
    func testWhatWasOpenedIsTheAppOfTheTaskWhoeverIsInFront() async {
        let end = await end(front: mail) { scene, runner in
            await runner.moveOn(to: .opened(3), of: .open("Safari"))
            scene.at(0.5); scene.clicks(); scene.bring(pages)
            scene.at(1); await runner.follow(isWait: true)
        }
        XCTAssertEqual(end, End(app: 3, window: 30, front: 2, needsLook: true))
    }

    /// A page in a window of its own, in the browser that they are using. That names theirs again by then.
    func testAWindowOfItsOwnStaysTheOneOfTheTask() async {
        let end = await end(front: safari) { scene, runner in
            await runner.moveOn(to: .opened(3, window: 31), of: .open("https://example.com"))
            scene.at(1); await runner.follow(isWait: true)
            scene.at(2); await runner.follow()
        }
        XCTAssertEqual(end, End(app: 3, window: 31, front: 3))
    }
}
