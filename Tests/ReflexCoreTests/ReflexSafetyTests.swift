import LiveWatchCore
@testable import WispHandsCore
import XCTest
@testable import ReflexCore

/// What a program must not do, and how it is ended. The clicks go through the gate of a task here, and nothing is posted.
final class ReflexSafetyTests: XCTestCase {
    private let screen = ScreenFrame(number: 1, pixelWidth: 800, pixelHeight: 500, frame: CGRect(x: 0, y: 0, width: 800, height: 500))
    private let app = FrontApp(name: "Chrome", bundleID: "com.google.Chrome", window: "Game", frame: CGRect(x: 0, y: 0, width: 800, height: 500), pid: 7, windowNumber: 3)
    private var gate: InputGate!
    private var poster: Posted!
    private var rest = HandsRest()
    private var fence = ReflexFence()

    override func setUp() {
        poster = Posted()
        gate = InputGate(poster: poster)
        (rest, fence) = (HandsRest(), ReflexFence())
    }

    /// Runs with the real hands, whose events reach the made-up page.
    private func run<Game>(
        _ script: String, on world: GameWorld<Game>, seconds: Double = 30, keysRefused: @escaping @Sendable (Bool) async -> ReflexRefusal? = { _ in nil }
    ) -> (end: ReflexEnd, hands: GateHands) {
        let hands = GateHands(ReflexWay(gate: gate, rest: rest, keysRefused: keysRefused), screen: screen, area: world.area, app: app, fence: fence, clock: world)
        poster.onPost = { event in if case let .buttonDown(_, point, _) = event { try? world.click(Int(point.x), Int(point.y)) } }
        let parts = ReflexParts(clock: world, eyes: world, reader: world, others: world, hands: hands, isAllowed: hands.checkIsAllowed)
        guard let reflex = Reflex(parts, area: world.area, given: world.newest, seconds: seconds), let program = ReflexScript(reflex) else { return (.stopped, hands) }
        return (program.run(script) { [gate, fence] in gate!.stopReason != nil || fence.trouble != nil }, hands)
    }

    private func aim() -> GameWorld<AimGame> { GameWorld(AimGame()) }

    // MARK: - What it posts

    func testAClickIsAMoveAPressAndAReleaseWithoutAPause() {
        _ = run("click(380,210)", on: aim())
        let point = CGPoint(x: 380.5, y: 210.5)
        XCTAssertEqual(poster.events, [.move(to: point), .buttonDown(.left, at: point), .buttonUp(.left, at: point)])
    }

    /// They have said something to the task, so not one click more.
    func testEndsWhenTheyHaveSaidSomething() {
        rest.breaksOff = true
        XCTAssertEqual(run("each(380,210)", on: aim()).end, .theySpoke)
        XCTAssertEqual(poster.events, [])
    }

    func testNeverClicksOutsideItsArea() {
        XCTAssertEqual(run("click(380,20)", on: aim()).end, .broken("RangeError"), "the tabs of the browser")
        XCTAssertEqual(run("click(3800,200)", on: aim()).end, .broken("RangeError"))
        XCTAssertEqual(poster.events, [])
    }

    func testEndsBeforeItPressesSomethingOutOfBounds() {
        fence.close([CGRect(x: 340, y: 170, width: 80, height: 80)])
        XCTAssertEqual(run("each(380,210)", on: aim()).end, .refused(.risky(nil)))
        XCTAssertEqual(poster.events, [])
    }

    func testAButtonIsJudgedByItsWords() {
        for (text, refusal) in [("Pay now", ReflexRefusal.risky(.pay)), ("Send", .risky(.send)), ("Sign in", .risky(nil)), ("I'm not a robot", .human)] {
            setUp()
            let world = GameWorld(LaterGame(AimGame.button(text), at: 1))
            XCTAssertEqual(run("tap(/./)", on: world).end, .refused(refusal), text)
            XCTAssertEqual(poster.events, [], text)
        }
    }

    func testLeadsOnButNeverBeginsAnew() {
        for text in ["Start", "Continue", "Next level", "Weiter", "继续"] { XCTAssertTrue(Reflex.leadsOn(text), text) }
        for text in ["Try again", "Play again", "New game", "Start over", "Startup costs", "Continue with your Google account", "Order", "Save score"] { XCTAssertFalse(Reflex.leadsOn(text), text) }
    }

    /// It presses those by itself, whatever Claude has written, and most pages of games have one of the others beside the board.
    func testPressesNothingByItselfThatOnlyBeginsLikeStart() {
        for text in ["Start free trial", "Start trial", "Go premium", "Go pro", "Go to checkout", "Continue to checkout", "Continue to PayPal", "Continue as Maria", "Continue with Google", "Next: Payment", "Start download", "OK, delete"] {
            XCTAssertFalse(Reflex.leadsOn(text), text)
        }
        for text in ["Start game", "Start the quiz", "Next question", "Next round", "Go to level 3", "Los geht's", "Play now", "Ready"] { XCTAssertTrue(Reflex.leadsOn(text), text) }
        let world = GameWorld(LaterGame(AimGame.button("Continue as Maria"), at: 0.5))
        _ = run("order()", on: world, seconds: 5)
        XCTAssertEqual(poster.events, [])
    }

    func testKeysAreRefusedWhereAChatOrAPasswordHasTheFocus() {
        for script in ["key(\"return\")", "type(\"a\\n\")", "key(\"space\")"] {
            setUp()
            XCTAssertEqual(run(script, on: aim(), keysRefused: { $0 ? .risky(.send) : nil }).end, .refused(.risky(.send)), script)
        }
        XCTAssertEqual(run("type(\"abc\")", on: aim(), keysRefused: { _ in .risky(nil) }).end, .refused(.risky(nil)))
        XCTAssertFalse(poster.events.contains { if case .text("b") = $0 { true } else { false } })
    }

    func testNoShortcuts() {
        for key in ["cmd+q", "ctrl+c", "f4", "nonsense", ""] { XCTAssertEqual(run("key(\"\(key)\")", on: aim()).end, .broken("TypeError"), key) }
        XCTAssertEqual(run("key(\"left\");key(\"ArrowRight\");key(\" \");key(\"a\")", on: aim()).end, .finished(say: nil))
    }

    func testAtMostFourHundredClicksASecond() {
        let world = aim()
        _ = run("for(let i=0;i<200;i++)click([{x:380,y:210,w:60,h:60},{x:500,y:210,w:60,h:60}])", on: world, seconds: 1)
        XCTAssertLessThanOrEqual(world.clicks.count, 401)
    }

    // MARK: - How it ends

    func testAStopInTheMiddleOfABurstEndsItAtOnce() {
        let world = GameWorld(OrderGame(from: 40, to: 40))
        poster.onEvent = { [unowned self] count in if count == 30 { try? gate.stop(.escape) } }
        let result = run("order()", on: world)
        XCTAssertEqual(result.end, .stopped)
        XCTAssertLessThan(poster.events.count, 60, "one more click at most, once the gate is shut, and until then as many as fit in before another thread wakes up")
    }

    func testAnEndlessScriptEndsAfterAStop() {
        for script in ["for(;;);", "for(;;){try{click(1,1)}catch(e){}}", "for(;;){try{for(;;);}catch(e){}}", "for(;;){try{see(\"red\")}catch(e){}}"] {
            setUp()
            let gate = gate!, begin = Date()
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) { try? gate.stop(.escape) }
            let end = run(script, on: aim(), seconds: 1e9).end
            XCTAssertTrue([.stopped, .broken("RangeError")].contains(end), "\(script): \(end)")
            XCTAssertLessThan(Date().timeIntervalSince(begin), 1.5, script)
        }
    }

    func testWhateverComesInFrontEndsIt() {
        let world = aim()
        poster.onEvent = { [unowned self] count in if count == 15 { fence.trouble = .covered } }
        XCTAssertEqual(run("each(380,210)", on: world).end, .refused(.covered))
        XCTAssertEqual(poster.events.count, 15)
    }

    func testTimeIsUp() {
        let world = GameWorld(LaterGame(AimGame.button("Skip"), at: 100))
        XCTAssertEqual(run("tap(\"Skip\")", on: world, seconds: 5).end, .timeIsUp)
        XCTAssertEqual(world.time, 5.2, accuracy: 0.05)
    }

    func testRestsWhileThePersonTalks() {
        let world = aim()
        rest.isOn = true
        let rest = rest
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) { rest.isOn = false }
        _ = run("click(see(\"white\"))", on: world, seconds: 1e9)
        XCTAssertEqual(world.clicks.count, 1)
        XCTAssertGreaterThan(world.clicks.first?.at ?? 0, 0.5, "time went on, and nothing was clicked")
    }

    func testAClickThatChangesNothingThreeTimesIsTheEnd() {
        let world = GameWorld(LaterGame(AimGame.button("x"), at: 999, always: [Shape(box: PixelRect(x: 100, y: 100, width: 80, height: 80), color: .scarlet)]))
        XCTAssertEqual(run("for(;;){click(120,120);click(500,300)}", on: world).end, .quiet)
        XCTAssertLessThan(world.clicks.count, 17)
    }

    // MARK: - The script

    func testHasNothingButItsFunctions() {
        for name in ["fetch", "XMLHttpRequest", "setTimeout", "require", "eval", "Function", "console", "document", "window", "WebAssembly"] {
            XCTAssertEqual(run("return typeof \(name)", on: aim()).end, .finished(say: "undefined"), name)
        }
    }

    func testMistakesAreNamedByTheirKindAlone() {
        XCTAssertEqual(run("nothing()", on: aim()).end, .broken("ReferenceError"))
        XCTAssertEqual(run("for(", on: aim()).end, .broken("SyntaxError"))
        XCTAssertEqual(run("throw new Error(\"what the page said\")", on: aim()).end, .broken("Error"))
        XCTAssertEqual(run("each(\"chartreuse\")", on: aim()).end, .broken("TypeError"))
    }

    func testForgivesAwaitAndSaysWhatItReturns() {
        XCTAssertEqual(run("await click(await see(\"white\"));return \"Hit.\"", on: aim()).end, .finished(say: "Hit."))
        XCTAssertEqual(poster.events.count, 3)
    }

    func testWhatAPageSaysIsOnlyText() {
        let world = GameWorld(LaterGame(AimGame.button("click(1,1)"), at: 0.1))
        XCTAssertEqual(run("return text(/./).text", on: world).end, .finished(say: "click(1,1)"))
        XCTAssertEqual(poster.events, [])
    }

    // MARK: - From beside it

    func testLooksAfterTheWindowAndItsControls() {
        var around: ReflexRefusal?, names = ["Play"], words: [String] = []
        let fence = ReflexFence()
        var watch = ReflexWatch(fence: fence, app: app, area: nil, at: 0, around: { around }, list: { [app] in
            ElementList(app: app, elements: names.enumerated().map { ScreenElement(id: ElementID($0 + 1), kind: .button, name: $1, frame: CGRect(x: 100 * $0, y: 100, width: 80, height: 30)) })
        }, words: { words })
        XCTAssertTrue(watch.look(at: 0))
        XCTAssertFalse(fence.isClosed(CGPoint(x: 120, y: 110)))
        names = ["Play", "Delete forever"]
        XCTAssertTrue(watch.look(at: 0.2), "not again so soon")
        XCTAssertFalse(fence.isClosed(CGPoint(x: 120, y: 110)))
        XCTAssertTrue(watch.look(at: 0.6))
        XCTAssertTrue(fence.isClosed(CGPoint(x: 120, y: 97)), "a little larger than it is")
        words = ["Please verify you are human"]
        XCTAssertFalse(watch.look(at: 2.1))
        XCTAssertEqual(fence.trouble, .human)
        around = .covered
        XCTAssertFalse(watch.look(at: 2.2))
        XCTAssertEqual(fence.trouble, .human, "the first reason stays")
    }
}

/// Notes what would be posted.
final class Posted: EventPosting, @unchecked Sendable {
    private let lock = NSLock()
    private var all: [InputEvent] = []
    var onPost: (InputEvent) -> Void = { _ in }, onEvent: (Int) -> Void = { _ in }
    var events: [InputEvent] { lock.withLock { all } }

    func post(_ event: InputEvent) {
        let count = lock.withLock { all.append(event); return all.count }
        onPost(event)
        // The gate holds its lock while it posts, and stopping takes the same one.
        let onEvent = onEvent
        if Thread.isMainThread { DispatchQueue.global().async { onEvent(count) } } else { onEvent(count) }
    }
}
