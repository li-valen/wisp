import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// A page that Wisp opens while the person writes in window 10 of the same browser. On closures, with a clock that is moved by hand.
final class OwnWindowTests: XCTestCase {
    private let browser = Browser()

    /// The browser is process 7. The numbers of its new windows begin at 12.
    private final class Browser: @unchecked Sendable {
        let hold = HoldBench(), poster = HandsTestPoster()
        var shown: Set<Int> = [10, 11], named: Int? = 10, isFullScreen = false
        var quiet: Duration = .seconds(5), isMenuOpen = false, isKeyboardTaken = false, isSpotlightOpen = false
        /// How long the new window takes, and the page in it. Nil if it never comes.
        var windowTime: Duration? = .milliseconds(200), pageTime: Duration? = .milliseconds(30)
        /// What a page opens by itself, if the browser is set to that.
        var pageWindow: Int?
        var answer: Result<pid_t, any Error> = .success(7)
        /// Runs in each pause, and whenever somebody looks at what the browser shows.
        var onSleep: (Browser) -> Void = { _ in }, onView: (Browser) -> Void = { _ in }
        private(set) var title = "Mail"
        private var next = 12
        private var clock: Duration = .zero
        private var later: [(at: Duration, happens: () -> Void)] = []

        func after(_ time: Duration?, _ happens: @escaping () -> Void) { if let time { later.append((clock + time, happens)) } }

        func note(_ words: String) { hold.note(words) }
        func forget() { (title, shown) = ("Start Page", [10, 11, 12]); hold.forget() }

        private func pause(_ time: Duration) {
            clock += time
            hold.advance(by: time)
            let due = later.filter { $0.at <= clock }
            later.removeAll { $0.at <= clock }
            due.forEach { $0.happens() }
            onSleep(self)
        }

        private func opens(_ window: Int, _ title: String) {
            shown.insert(window)
            (named, self.title) = (window, title)
            note("window \(window)")
        }

        private(set) lazy var beside = makeBeside()

        private func makeBeside() -> OwnWindow {
            poster.onPost = { [self] event in
                guard event == .keyDown(OwnWindow.newWindow) else { return }
                note("cmd+n")
                after(windowTime) {
                    self.opens(self.next, "Start Page")
                    self.next += 1
                }
            }
            let mac = LoanMac(
                quiet: { [self] in quiet }, sinceInput: { .seconds(5) }, sinceSwitch: { .seconds(5) }, sinceUse: { .seconds(5) }, sinceTyping: { .seconds(5) }, sinceClick: { .seconds(5) }, isMenuOpen: { [self] in isMenuOpen },
                isKeyboardElsewhere: { [self] in isSpotlightOpen }, pointer: { nil }, movePointer: { _ in }, keys: hold.mac
            )
            let windows = AppWindows(
                named: { [self] _ in named.map { AppWindows.Named(number: $0, isFullScreen: isFullScreen) } }, shown: { [self] _ in shown },
                bringUp: { [self] _, window in
                    note("back to \(window)")
                    named = window
                }, isKeyboardTaken: { [self] in isKeyboardTaken }
            )
            return OwnWindow(mac: mac, windows: windows, opens: { [self] _, activates, reply in
                note(activates ? "in front" : "page")
                reply(answer)
                after(pageTime) { if let window = self.pageWindow { self.opens(window, "Form") } else { self.title = "Form" } }
            }, view: { [self] _ in
                onView(self)
                return Workspace.View(window: nil, title: title)
            }, sleep: { [self] in pause($0) })
        }
    }

    private func open(_ address: String = "https://example.com", through gate: InputGate? = nil) async throws -> HandsEffect {
        let beside = browser.beside, link = Workspace.Item.link(try XCTUnwrap(URL(string: address)))
        let theirs = try XCTUnwrap(try beside.theirs(in: 7))
        return try await beside.open(link, beside: theirs, in: 7, through: gate ?? InputGate(poster: browser.poster))
    }

    private func assertFails<Failure: Error & Equatable>(_ expected: Failure, _ message: String = "", through gate: InputGate? = nil, line: UInt = #line) async {
        do {
            _ = try await open(through: gate)
            XCTFail("it was opened \(message)", line: line)
        } catch { XCTAssertEqual(error as? Failure, expected, "\(error) \(message)", line: line) }
        XCTAssertEqual([browser.hold.opened - browser.hold.closed, browser.named ?? 0], [0, 10], message, line: line)
    }

    private func type(_ code: CGKeyCode) throws {
        XCTAssertTrue(browser.hold.feeds(.keyDown, try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true))))
    }

    // MARK: - Beside other hands of Wisp's

    /// "Type hello", said while the new window is there and empty: that would end up in its address field. And while they talk, none is opened.
    func testOtherHandsWaitUntilTheirWindowIsBack() async throws {
        let rest = HandsRest(), gate = InputGate(poster: browser.poster, rest: rest)
        var wasInTheWay = false
        browser.onSleep = { browser in
            guard !rest.isOn, browser.named == 12 else { return }
            rest.isOn = true
            let isFree = XCTestExpectation(description: "Nobody waits"), waiting = Task {
                try await rest.isAtRest()
                isFree.fulfill()
            }
            wasInTheWay = XCTWaiter().wait(for: [isFree], timeout: 0.1) == .timedOut
            waiting.cancel()
        }
        _ = try await open(through: gate)
        XCTAssertTrue(wasInTheWay)
        try await rest.isAtRest()
        browser.onSleep = { _ in }
        browser.forget()
        await assertFails(NeedsHands(), "they still talk", through: gate)
        XCTAssertEqual(browser.hold.order, [])
    }

    // MARK: - In which order

    func testThePageGoesToANewWindowAndTheirsHasTheKeysAgain() async throws {
        let effect = try await open()
        XCTAssertEqual(effect, .opened(7, window: 12))
        XCTAssertEqual(browser.hold.order, ["alarm", "tap", "cmd+n", "window 12", "page", "back to 10", "let go"])
        XCTAssertEqual(browser.named, 10)
        XCTAssertEqual(browser.poster.pressed, [OwnWindow.newWindow])
    }

    /// They do not break it off, and what they type is not for the address of the new window.
    func testTheirKeysComeAfterItInTheirOwnWindow() async throws {
        browser.onSleep = { [weak self] browser in
            guard browser.named == 12, browser.hold.order.last == "window 12" else { return }
            do { try self?.type(4) } catch { XCTFail("\(error)") }
        }
        let effect = try await open()
        XCTAssertEqual(effect, .opened(7, window: 12))
        XCTAssertEqual(browser.hold.order.suffix(3), ["back to 10", "let go", "down 4 to 7"])
    }

    func testAPageThatOpensAWindowOfItsOwnIsFoundThere() async throws {
        browser.pageWindow = 13
        let effect = try await open()
        XCTAssertEqual(effect, .opened(7, window: 13))
        XCTAssertEqual(browser.named, 10)
    }

    /// As it would be in front, where each page is a tab of the same window.
    func testTheNextPageOfTheTaskGoesToTheSameWindow() async throws {
        let gate = InputGate(poster: browser.poster)
        _ = try await open(through: gate)
        browser.forget()
        let effect = try await open(through: gate)
        XCTAssertEqual(effect, .opened(7, window: 12))
        XCTAssertEqual(browser.hold.order.filter { $0 != "alarm" }, ["tap", "back to 12", "page", "back to 10", "let go"])
        browser.shown.remove(12)
        let closed = try await open(through: gate)
        XCTAssertEqual(closed, .opened(7, window: 13), "the person has closed it")
        let other = try await open()
        XCTAssertEqual(other, .opened(7, window: 14), "another task gets one of its own")
        XCTAssertEqual(browser.poster.pressed.count, 3)
    }

    // MARK: - When it does not work

    func testWithoutANewWindowNothingIsOpened() async {
        browser.windowTime = nil
        await assertFails(HandsFailure.theirWindow)
        XCTAssertFalse(browser.hold.order.contains("page"))
    }

    /// The page could still be on its way when their window has the keys again.
    func testAWindowThatComesTooLateGetsNoPage() async {
        browser.windowTime = .milliseconds(1_120)
        await assertFails(HandsFailure.theirWindow)
        XCTAssertFalse(browser.hold.order.contains("page"))
    }

    func testItWaitsUntilTheirHandsRest() async {
        let causes: [(String, (Browser) -> Void)] = [
            ("they type", { $0.quiet = .milliseconds(300) }), ("a menu", { $0.isMenuOpen = true }), ("a password", { $0.hold.isProtected = true }),
            ("Wisp's panel", { $0.isKeyboardTaken = true }), ("Spotlight", { $0.isSpotlightOpen = true }),
        ]
        for (name, cause) in causes {
            browser.isSpotlightOpen = false
            (browser.quiet, browser.isMenuOpen, browser.hold.isProtected, browser.isKeyboardTaken) = (.seconds(5), false, false, false)
            cause(browser)
            await assertFails(NeedsHands(), name)
        }
        XCTAssertEqual(browser.poster.events, [])
    }

    func testItNeedsToHoldTheirKeysAndLeavesAFullScreenWindowAlone() async {
        browser.hold.allowsTap = false
        await assertFails(HandsFailure.theirWindow)
        (browser.hold.allowsTap, browser.isFullScreen) = (true, true)
        await assertFails(HandsFailure.theirWindow, "the new one would get a desktop of its own")
        XCTAssertEqual(browser.poster.events, [])
    }

    /// macOS puts the address into its message.
    func testAPageThatCannotBeOpenedGivesTheirWindowBack() async {
        browser.answer = .failure(CocoaError(.fileNoSuchFile))
        await assertFails(HandsFailure.system("macOS could not open it, error 4"))
    }

    // MARK: - It always ends

    func testAStopGivesTheirWindowBack() async throws {
        let gate = InputGate(poster: browser.poster)
        browser.onSleep = { if $0.named == 12 { do { try gate.stop(.escape) } catch { XCTFail("\(error)") } } }
        await assertFails(HandsStopped(reason: .escape), through: gate)
        XCTAssertFalse(browser.hold.order.contains("page"))
        XCTAssertEqual(browser.hold.order.suffix(2), ["back to 10", "let go"])
    }

    /// The server takes its time. The window is the task's all the same, but its cursor is in the address field, so Claude looks first. Their window is
    /// back while their keys are still held.
    func testAPageThatDoesNotComeInTimeIsNotSaidToBeThere() async throws {
        browser.pageTime = nil
        browser.onSleep = { [weak self] browser in
            guard browser.hold.order.last == "page" else { return }
            do { try self?.type(4) } catch { XCTFail("\(error)") }
            browser.note("typed")
        }
        let effect = try await open()
        XCTAssertEqual(effect, .notInSight(7, window: 12))
        XCTAssertEqual(Array(browser.hold.order.drop { $0 != "typed" }.prefix(4)), ["typed", "back to 10", "let go", "down 4 to 7"])
        XCTAssertEqual(browser.named, 10)
    }

    /// The browser hangs in the middle of it.
    func testAtTheLimitTheirWindowComesBackBeforeTheirKeys() async throws {
        browser.onSleep = { [weak self] browser in
            guard browser.hold.order.last == "window 12" else { return }
            do { try self?.type(4) } catch { XCTFail("\(error)") }
            browser.note("typed")
            browser.hold.advance(by: .seconds(2))
        }
        await assertFails(HandsFailure.interrupted)
        XCTAssertEqual(Array(browser.hold.order.drop { $0 != "typed" }.prefix(4)), ["typed", "let go", "back to 10", "down 4 to 7"])
        XCTAssertFalse(browser.hold.order.contains("page"))
    }

    /// Wisp's main thread was busy between finding the window and sending the page.
    func testAPageIsNotSentWhenTheTimeForItIsOver() async throws {
        browser.onView = { $0.hold.advance(by: .milliseconds(1_000)) }
        await assertFails(HandsFailure.theirWindow)
        XCTAssertFalse(browser.hold.order.contains("page"), "it would become a tab over what they write")
    }

    // MARK: - A mail

    /// It always gets a window of its own. An empty one beside it would stay in the drafts.
    func testAMailAddressOpensOneWindowAndNoEmptyOne() async throws {
        (browser.pageWindow, browser.pageTime) = (13, .milliseconds(150))
        let effect = try await open("mailto:anna@example.com")
        XCTAssertEqual(effect, .opened(7, window: 13))
        XCTAssertEqual(browser.hold.order, ["alarm", "tap", "page", "window 13", "back to 10", "let go"])
        XCTAssertEqual(browser.poster.events, [])
        browser.pageTime = nil
        let late = try await open("mailto:anna@example.com")
        XCTAssertEqual(late, .notInSight(7))
        XCTAssertEqual(browser.named, 10)
    }
}
