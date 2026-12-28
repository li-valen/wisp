import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// Short commands of somebody who goes on with something else before they are carried out: with the real reader, hands and loan on a made-up Mac. They
/// were meant for the window in front when they were asked for, and neither the front nor the keyboard is taken for them.
@MainActor
final class OwnBesideTests: XCTestCase {
    private let area = CGRect(x: 100, y: 100, width: 800, height: 600)
    private let mac = FakeMac()
    private let stage = MacStage()
    private let new = KeyChord(.character("n"), .command)
    /// Of the shortcuts that have reached Pages.
    private let arrived = CallNotes()
    private var letter = MacNode(mac: FakeMac(), id: 0), note = MacNode(mac: FakeMac(), id: 0)

    override func setUp() async throws {
        let pages = mac.addApp("Pages", "com.apple.Pages", window: "Letter", shortcuts: [new: { [arrived] _ in arrived.all.append("cmd+n") }])
        letter = mac.add("AXTextArea", "Letter", at: area, in: pages)
        note = mac.add("AXTextArea", "Note", at: area, in: mac.addApp("Notes", "com.apple.Notes", window: "Groceries"))
        [letter, note].forEach(mac.putFocus)
    }

    private lazy var own: OwnSteps = {
        let mac = mac, reader = ElementReader(desktop: mac, waking: mac)
        return OwnSteps(tools: HandsTools(
            listing: reader, hands: MacHands(
                desktop: mac, node: { await reader.node(for: $0) }, apps: mac, fronts: mac.fronts, lender: mac.lender, waking: mac, pauseInputMethod: { nil }
            ), settling: ScreenSettler(events: MacEvents(mac: mac)), watcher: MacWatcher(), poster: mac, person: mac.person
        ), stage: stage)
    }()

    private var pages: Int32? { mac.apps["Pages"]?.pid }

    /// They ask in Pages, `happens`, and then it is carried out.
    private func ask(for command: HandCommand, _ happens: () async throws -> Void = {}) async throws -> HandsOutcome {
        let asked = ContinuousClock.now, app = pages
        try await Task.sleep(for: .milliseconds(5))
        try await happens()
        return try await own.run(on: [FakeMac.screen], asksBeforeRisky: true, askedAt: asked, askedIn: FrontApp(name: "", bundleID: "", pid: app)) { _ in [HandStep(command, isSafe: true)] }
    }

    private func failure(of command: HandCommand, _ happens: () async throws -> Void) async throws -> HandsFailure? {
        do {
            _ = try await ask(for: command, happens)
            return nil
        } catch let failure as HandsFailure { return failure }
    }

    private func milliseconds(_ work: () async throws -> Void) async rethrows -> Double {
        let begin = ContinuousClock.now
        try await work()
        return begin.duration(to: .now) / .milliseconds(1)
    }

    // MARK: - Hands off

    func testNobodyWaitsForHandsThatHaveOnlyAsked() async throws {
        mac.personTypes("Dear Ann, ")
        let time = try await milliseconds { _ = try await ask(for: .type(text: "see you")) }
        XCTAssertEqual(mac.value(letter), "Dear Ann, see you")
        XCTAssertLessThan(time, 150)
        mac.personMoves(to: CGPoint(x: 300, y: 300))
        let scroll = try await milliseconds { _ = try await ask(for: .scroll(.down, steps: 1, at: .pixel(PicturePixel(x: 300, y: 300)))) }
        XCTAssertLessThan(scroll, 150)
    }

    // MARK: - They have gone to another app

    func testATextGoesWhereItWasAskedForAndNotWhereTheyAreNow() async throws {
        let end = try await ask(for: .type(text: "see you")) { mac.personGoes(to: "Notes") }
        XCTAssertEqual(end, .done(""))
        XCTAssertEqual([mac.value(letter), mac.value(note)], ["see you", ""])
        XCTAssertEqual(mac.frontName, "Notes", "They keep the front")
        XCTAssertEqual(mac.postedToScreen, [], "and the keyboard")
    }

    /// It needs the front. Whoever pauses lends it for a moment, and has everything back after that.
    func testAShortcutBorrowsTheFrontOnceTheyPause() async throws {
        let end = try await ask(for: .key(new)) {
            mac.personGoes(to: "Notes")
            _ = Task { [mac] in
                try await Task.sleep(for: .milliseconds(200))
                mac.personRests()
            }
        }
        XCTAssertEqual(end, .done(""))
        XCTAssertEqual(arrived.all, ["cmd+n"])
        XCTAssertEqual(mac.frontName, "Notes")
        XCTAssertEqual(mac.loans.first, "hold")
    }

    /// Nobody wants "new tab" to happen half a minute after they have said it.
    func testAShortcutIsDroppedIfTheyGoOnTyping() async throws {
        var writer: Task<Void, any Error>?
        let time = try await milliseconds {
            let failure = try await failure(of: .key(new)) {
                mac.personGoes(to: "Notes")
                writer = Task { [mac] in
                    while !Task.isCancelled {
                        mac.personTypes("x")
                        try await Task.sleep(for: .milliseconds(50))
                    }
                }
            }
            XCTAssertEqual(failure, .onlyInFront)
        }
        writer?.cancel()
        XCTAssertLessThan(time, 5_000)
        XCTAssertEqual(arrived.all, [])
        XCTAssertEqual(mac.loans, [], "Nothing was borrowed")
        XCTAssertEqual(mac.value(letter), "")
    }

    /// Two windows of the same app: a chat and the essay.
    func testAnotherWindowOfTheSameAppCountsLikeAnotherApp() async throws {
        let closed = CallNotes(), close = KeyChord(.character("w"), .command)
        let chat = mac.addApp("Chrome", "com.google.Chrome", window: "WhatsApp", shortcuts: [close: { mac in
            closed.all.append(mac.apps["Chrome"]?.window.flatMap { mac.items[$0]?.title } ?? "")
        }])
        let message = mac.add("AXTextArea", "Type a message", at: area, in: chat)
        let essay = mac.add("AXTextArea", "Essay", at: area, in: mac.openWindow("Essay - Google Docs", in: "Chrome"))
        [message, essay].forEach(mac.putFocus)
        for command in [HandCommand.type(text: "see you at five"), .key(close)] {
            mac.bringUp(chat.id)
            let asked = ContinuousClock.now, there = FrontApp(name: "", bundleID: "", pid: mac.apps["Chrome"]?.pid, windowNumber: chat.id)
            try await Task.sleep(for: .milliseconds(5))
            mac.personClicks(essay)
            mac.personTypes("One ")
            mac.personRests()
            _ = try await own.run(on: [FakeMac.screen], asksBeforeRisky: true, askedAt: asked, askedIn: there) { _ in [HandStep(command, isSafe: true)] }
        }
        mac.personTypes("two")
        XCTAssertEqual([mac.value(message), mac.value(essay)], ["see you at five", "One One two"])
        XCTAssertEqual(closed.all, ["WhatsApp"])
    }

    // MARK: - They use the very window

    /// The middle of a word is no place for a text of Wisp's.
    func testATextWaitsUntilTheyPause() async throws {
        let end = try await ask(for: .type(text: "See you.")) {
            mac.personTypes("Hello")
            _ = Task { [mac] in
                for letter in " Ann. " {
                    try await Task.sleep(for: .milliseconds(60))
                    mac.personTypes(String(letter))
                }
                mac.personRests()
            }
        }
        XCTAssertEqual(end, .done(""))
        XCTAssertEqual(mac.value(letter), "Hello Ann. See you.")
    }

    func testAClickWaitsUntilTheMouseRests() async throws {
        let pressed = CallNotes(), window = try XCTUnwrap(try mac.frontWindow())
        mac.add("AXButton", "Reply", at: CGRect(x: 1000, y: 100, width: 80, height: 30), in: window) { $0.act = { _ in pressed.all.append("Reply") } }
        let moves = Task { [mac] in
            for step in 0..<20 {
                mac.personMoves(to: CGPoint(x: 400 + step, y: 300))
                try await Task.sleep(for: .milliseconds(20))
            }
        }
        let time = try await milliseconds {
            _ = try await ask(for: .click(.pixel(PicturePixel(x: 1040, y: 110)))) { try await Task.sleep(for: .milliseconds(10)) }
        }
        try await moves.value
        XCTAssertEqual(pressed.all, ["Reply"])
        XCTAssertGreaterThan(time, 400)
        XCTAssertEqual(mac.pointer, CGPoint(x: 419, y: 300), "and it is where they have left it")
    }

    /// What is under the pointer is asked for again after a wait.
    func testAScrollIsAboutThePointerAsItIsThen() async throws {
        var places: [CGPoint] = []
        mac.personMoves(to: CGPoint(x: 300, y: 300))
        let asked = ContinuousClock.now, mac = mac
        let moves = Task {
            for step in 0..<15 {
                try await Task.sleep(for: .milliseconds(20))
                mac.personMoves(to: CGPoint(x: 300 + step * 10, y: 300))
            }
        }
        try await Task.sleep(for: .milliseconds(30))
        _ = try await own.run(on: [FakeMac.screen], asksBeforeRisky: true, askedAt: asked, askedIn: nil) { _ in
            let place = mac.pointer
            places.append(place)
            return [HandStep(.scroll(.down, steps: 1, at: .pixel(PicturePixel(x: place.x, y: place.y))))]
        }
        try await moves.value
        XCTAssertEqual(places.count, 2)
        XCTAssertEqual(mac.pointer.x, 440, accuracy: 1, "Nobody pulls it back")
    }

    // MARK: - Opening

    /// They had only clicked once. By the time that it is there their hands rest, and it was all that they wanted.
    func testWhatWasOpenedComesForwardOnceTheirHandsRest() async throws {
        mac.launchTime = .milliseconds(200)
        let end = try await ask(for: .open("Notes")) { [mac, letter] in
            mac.personClicks(letter)
            _ = Task {
                try await Task.sleep(for: .milliseconds(100))
                mac.personRests()
            }
        }
        XCTAssertEqual(end, .done(""))
        XCTAssertEqual(mac.frontName, "Notes")
        XCTAssertNil(own.opened, "There is nothing to tell")
    }

    func testWhatWasOpenedStaysBehindSomebodyWhoTypes() async throws {
        let end = try await ask(for: .open("Notes")) { mac.personTypes("Dear Ann") }
        XCTAssertEqual(end, .done(""))
        XCTAssertEqual(mac.frontName, "Pages")
        XCTAssertEqual(own.opened?.opener, mac.apps["Notes"]?.pid)
    }

    /// That is neither a key nor a click.
    func testASwipeIsASignThatTheyHaveGoneOn() async throws {
        let mac = mac
        mac.addApp("Keynote", "com.apple.Keynote", window: "Talk")
        _ = try await ask(for: .open("Notes")) {
            mac.personSwipes(to: "Keynote", toldAfter: 0)
            try await Task.sleep(for: .milliseconds(30))
        }
        XCTAssertEqual(mac.frontName, "Keynote")
    }
}
