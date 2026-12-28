import HeadStartCore
import WispCore
import WispHandsCore
import WispHandsFakes
import XCTest
@testable import Wisp

/// The owner's rule about the front, all the way through the app: whoever has gone on with something else keeps it, and hears where the app is.
/// Merging `AppState` by hand could lose it, and nothing below the app would notice.
@MainActor
final class OpenFrontTests: EarlyTestCase {
    private var front: FrontHands { hands as! FrontHands }

    private func app(hearing words: String = "open Notes", running: Bool = true) throws -> AppState {
        hands = FrontHands()
        (mac.apps, mac.front) = ([AppName(name: "Notes", isRunning: running)], "Mail")
        return try app(words)
    }

    private func showsNotice(_ words: String, in app: AppState) async throws { try await eventually(words) { app.notice == words && app.phase == .idle } }

    // MARK: - Whose the front is

    /// The last words are still being recognized, and they write somewhere else already.
    func testSomebodyWhoTypesBeforeTheWordsAreThereKeepsTheFront() async throws {
        for typesAfter in [true, false] {
            let app = try app(running: false)
            app.beginListening()
            try await pass(700)
            if !typesAfter { front.touch() }  // the keys that end the hold are such a touch as well
            app.finishListening()
            if typesAfter {
                try await pass(20)
                front.touch()
                XCTAssertEqual(front.mayTake, [], "not opened yet")
            }
            try await eventually("it was opened") { !self.front.mayTake.isEmpty }
            XCTAssertEqual(front.mayTake, [!typesAfter])
            await app.shutdown()
        }
    }

    func testATypedSentenceBringsItToTheFront() async throws {
        let app = try app()
        front.touch()
        app.ask("open Notes")
        try await eventually("it was opened") { !self.front.mayTake.isEmpty }
        XCTAssertEqual(front.mayTake, [true], "Return was pressed before it was asked")
        await app.shutdown()
    }

    // MARK: - Where it is

    func testWhatOpenedBehindIsSaidToBeThere() async throws {
        let app = try app()
        front.effect = .opened(7)
        front.front = { FrontApp(name: "Mail", bundleID: "com.apple.mail", pid: 5) }
        app.ask("open Notes")
        try await showsNotice("Notes is behind your window.", in: app)
        XCTAssertEqual(heard.all, [], "It is shown, and nobody is interrupted")
        await app.shutdown()
    }

    /// Music and Preview can be there without one, and a slow app takes longer than anybody waits.
    func testAnAppWithoutAWindowIsSaidToBeOpen() async throws {
        let app = try app()
        front.front = { FrontApp(name: "Mail", bundleID: "com.apple.mail", pid: 5) }
        front.effect = .notInSight(7)
        app.ask("open Notes")
        try await showsNotice("Notes is open, but has no window yet.", in: app)
        app.ask("open github.com")
        try await showsNotice("github.com is behind your window.", in: app)
        XCTAssertEqual(heard.all, [])
        await app.shutdown()
    }

    /// They write in the browser that opens the page. It has a window of its own then, and nobody would see it.
    func testAPageBehindTheirOwnWindowIsSaidToBeThere() async throws {
        let app = try app()
        front.front = { FrontApp(name: "Safari", bundleID: "com.apple.Safari", pid: 7) }
        front.effect = .opened(7, window: 9)
        app.ask("open github.com")
        try await showsNotice("github.com is behind your window.", in: app)
        await app.shutdown()
    }

    func testWhatIsInFrontNeedsNoWords() async throws {
        let app = try app()
        front.front = { FrontApp(name: "Notes", bundleID: "com.apple.Notes", pid: 7) }
        for effect in [HandsEffect.opened(7), .notInSight(7), .notInSight(nil), .done] {
            front.effect = effect
            let count = front.mayTake.count
            app.ask("open Notes")
            try await eventually("\(effect)") { self.front.mayTake.count > count && self.hands.watcher.onStop == nil }
            try await pass(50)
            XCTAssertNil(app.notice, "\(effect)")
        }
        await app.shutdown()
    }
}

/// Notes who may take the front, and says what was opened. The person is made up as well.
private final class FrontHands: NotedHands, @unchecked Sendable {
    private let lock = NSLock()
    private var may: [Bool] = [], touched: ContinuousClock.Instant?
    var effect = HandsEffect.done

    var mayTake: [Bool] { lock.withLock { may } }
    /// They press a key.
    func touch() { lock.withLock { touched = .now } }

    @MainActor override var tools: HandsTools {
        let person = Person(quiet: { .zero }, sinceInput: { [self] in lock.withLock { touched?.duration(to: .now) ?? .seconds(60) } }, sinceScroll: { .seconds(60) }, sinceSwitch: { .seconds(60) }, clipboard: { 0 })
        return HandsTools(listing: self, hands: Opening(noted: self), settling: self, watcher: watcher, poster: self, person: person)
    }

    private struct Opening: HandsActing {
        let noted: FrontHands
        func perform(_ command: HandCommand, aim: Aim, through gate: InputGate) async throws -> HandsEffect { try await perform(command, aim: aim, mayTakeFront: true, through: gate) }
        func perform(_ command: HandCommand, aim: Aim, mayTakeFront: Bool, through gate: InputGate) async throws -> HandsEffect {
            _ = try await noted.perform(command, aim: aim, through: gate)
            return noted.lock.withLock {
                noted.may += [mayTakeFront]
                return noted.effect
            }
        }
    }
}
