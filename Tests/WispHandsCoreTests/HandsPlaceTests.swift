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
        private var front: FrontApp?, came: Duration?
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
                (front, came) = (app, time)
            }
        }

        /// As far as anybody knows.
        func came(at seconds: Double) { lock.withLock { came = .milliseconds(Int(seconds * 1000)) } }

        // What the loop sees of it.

        var now: ContinuousClock.Instant { lock.withLock { start + time } }
        var gaveBack: [Int32] { lock.withLock { returns } }
        var frontPid: Int32? { lock.withLock { front?.pid } }
        var person: Person {
            let since = { @Sendable [self] (moment: Duration?) in moment.map { time - $0 } ?? .seconds(1_000_000) }
            return Person(
                quiet: { .zero }, sinceInput: { [self] in lock.withLock { since(input) } }, sinceScroll: { .seconds(1_000_000) },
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
        func inFront() async -> FrontApp? {
            lock.withLock { front.map { FrontApp(name: $0.name, bundleID: $0.bundleID, pid: $0.pid, since: came.map { start + $0 }) } }
        }
        func workplace() async -> FrontApp? { lock.withLock { place } }
        func work(in app: FrontApp?) async {
            lock.withLock {
                place = app.map { app in
                    FrontApp(name: app.name, bundleID: app.bundleID, pid: app.pid, windowNumber: app.windowNumber ?? focused[app.pid ?? 0])
                }
            }
        }
        func sight() async -> Sight {
            lock.withLock { front?.pid == place?.pid && focused[place?.pid ?? 0] == place?.windowNumber ? .inFront : .behind }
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
    /// - Parameters:
    ///   - theirs: Another window of Mail that they use, or did before.
    ///   - isAfterAYes: Whether they have clicked on "Go ahead" for it.
    private func end(
        front: FrontApp, theirs: Int? = nil, isAfterAYes: Bool = false, _ happens: (Scene, StepRunner) async -> Void
    ) async -> End {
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
        if isAfterAYes {
            scene.clicks()
            scene.at(0.01)
            runner.theirs = runner.theirs.answered(at: scene.now, hadGoneOn: false)
        }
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
            scene.at(10); await runner.follow(.afterWait)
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
        XCTAssertEqual(end, End(app: 1, window: 11, front: 1, gaveBack: [1]), "and their own window has its keys again")
    }

    // MARK: - Long after the step

    /// A call, or a swipe that nobody has told of. The task stays where it is, and nobody is pulled back.
    func testWhatComesUpLongAfterTheStepIsNotItsDoing() async {
        for moment in [StepRunner.Moment.afterStep, .beforeStep] {
            for front in [mail, pages] {
                let end = await end(front: front) { scene, runner in
                    scene.at(2.5); scene.bring(safari)
                    scene.at(2.6); await runner.follow(moment)
                }
                XCTAssertEqual(end, End(app: 1, window: 10, front: 3, needsLook: true))
            }
        }
    }

    /// Claude looks next, and nobody has touched anything: then it is where the task goes on. Somebody who types keeps it to themselves.
    func testBeforeALookItIsTakenIfNobodyIsThere() async {
        for isTyping in [false, true] {
            let end = await end(front: mail) { scene, runner in
                scene.at(3); scene.bring(safari)
                if isTyping { scene.types() }
                scene.at(3.5); await runner.follow(.beforeLook)
            }
            XCTAssertEqual(end, End(app: isTyping ? 1 : 3, window: isTyping ? 10 : 30, front: 3, needsLook: true))
        }
    }

    /// They read, with their hands still. Whatever comes up by itself then is for them.
    func testBeforeALookNothingIsTakenFromSomebodyWhoReads() async {
        for isAway in [false, true] {
            let end = await end(front: pages) { scene, runner in
                scene.at(0.3)
                if !isAway { scene.clicks() }
                scene.at(1); await runner.noteLook(isBehind: true)
                scene.at(6); scene.bring(safari)
                scene.at(6.5); await runner.follow(.beforeLook)
            }
            XCTAssertEqual(end.app, isAway ? 3 : 1, "nobody has touched anything since the question: \(isAway)")
            XCTAssertEqual([end.front, Int32(end.gaveBack.count)], [3, 0])
        }
    }

    /// macOS tells that an app has come to the front a moment after it is there. What is known until then is when it came the time before.
    func testWhenItCameUpBeforeSaysNothing() async {
        let end = await end(front: mail) { scene, runner in
            scene.at(6); scene.bring(safari); scene.came(at: -30)
            await runner.follow()
        }
        XCTAssertEqual(end, End(app: 1, window: 10, front: 3, needsLook: true))
    }

    /// Some take a moment, as with a loan. An app has its two seconds from then on.
    func testTheTimeOfAStepCountsFromItsEnd() async {
        let end = await end(front: pages) { scene, runner in
            scene.at(1.4); runner.noteEnd()
            scene.at(3); scene.bring(safari); scene.types()
            scene.at(3.2); await runner.follow()
        }
        XCTAssertEqual(end, End(app: 3, window: 30, front: 2, gaveBack: [2]))
    }

    /// It is asked for long after it has come up.
    func testWhenItCameUpCounts() async {
        let end = await end(front: pages) { scene, runner in
            scene.at(0.9); scene.bring(safari); scene.types()
            scene.at(4); await runner.follow()
        }
        XCTAssertEqual(end, End(app: 3, window: 30, front: 2, gaveBack: [2]))
    }

    /// Their click on "Go ahead" lies right before the step.
    func testAYesIsNoChangeOfApps() async {
        let end = await end(front: mail, isAfterAYes: true) { scene, runner in
            scene.at(0.4); scene.bring(safari)
            scene.at(0.6); await runner.follow()
        }
        XCTAssertEqual(end, End(app: 3, window: 30, front: 3))
    }

    // MARK: - Since Claude has looked

    /// What it writes next is for what it has seen.
    func testATextIsNotForAWindowThatClaudeHasNotSeen() async throws {
        for (command, looks) in [(HandCommand.type(text: "Milk"), true), (.click(.element(ElementID(1))), false)] {
            var threw = false
            let end = await end(front: mail) { scene, runner in
                await runner.noteLook(isBehind: false)
                scene.at(3); scene.names(11, in: mail)
                do { _ = try await runner.hasMovedOn(before: command) } catch { threw = (error as? StepRunner.HasToLook)?.isTheirDoing == false }
            }
            XCTAssertEqual(threw, looks, "\(command)")
            XCTAssertEqual(end, End(app: 1, window: 11, front: 1, needsLook: true))
        }
    }

    /// Going somewhere else holds nothing up once Claude has looked.
    func testTheirOwnChangeAfterALookIsNoReasonToLookAgain() async {
        let end = await end(front: mail) { scene, runner in
            await runner.noteLook(isBehind: false)
            scene.at(1); scene.clicks(); scene.bring(pages)
            scene.at(1.2); await runner.follow(.beforeStep)
        }
        XCTAssertEqual(end, End(app: 1, window: 10, front: 2))
    }

    // MARK: - Opening

    /// What lies over the window of the task by itself is no sign that they do something else.
    func testWhatComesUpByItselfIsNoSignThatTheyHaveGoneOn() async {
        for isTheirs in [false, true] {
            _ = await end(front: mail) { scene, runner in
                scene.at(1)
                if isTheirs { scene.clicks() }
                scene.bring(safari)
                scene.at(2)
                let hasGoneOn = await runner.hasGoneOn()
                XCTAssertEqual([hasGoneOn, runner.haveTouchedAnything], [isTheirs, isTheirs])
            }
        }
    }

    /// They have gone on before Wisp opened something: it stays the app of the task, and they keep theirs.
    func testWhatWasOpenedIsTheAppOfTheTaskWhoeverIsInFront() async {
        let end = await end(front: mail) { scene, runner in
            await runner.moveOn(to: .opened(3), of: .open("Safari"))
            scene.at(0.5); scene.clicks(); scene.bring(pages)
            scene.at(1); await runner.follow(.afterWait)
        }
        XCTAssertEqual(end, End(app: 3, window: 30, front: 2, needsLook: true))
    }

    /// A page in a window of its own, in the browser that they are using. That names theirs again by then.
    func testAWindowOfItsOwnStaysTheOneOfTheTask() async {
        let end = await end(front: safari) { scene, runner in
            await runner.moveOn(to: .opened(3, window: 31), of: .open("https://example.com"))
            scene.at(1); await runner.follow(.afterWait)
            scene.at(2); await runner.follow()
        }
        XCTAssertEqual(end, End(app: 3, window: 31, front: 3))
    }
}
