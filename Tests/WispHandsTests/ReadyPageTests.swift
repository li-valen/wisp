import WispHandsCore
import XCTest
@testable import WispHands

/// The map is opened while Claude is still thinking, and the step that wants it finds it there. All of it on a made-up Mac: nothing is really opened.
final class ReadyPageTests: XCTestCase {
    /// The browser is the process 7, and everything else 1.
    private final class Desk: @unchecked Sendable {
        var front: pid_t = 1, opened: [String] = [], title = "News", isRunning = true, sinceInput = Duration.seconds(60), brought = 0, fails = false

        var workspace: Workspace {
            Workspace(
                open: { [self] item, activates, answer in
                    guard case let .link(url) = item else { return }
                    opened.append((activates ? "front " : "behind ") + url.absoluteString)
                    if activates { front = 7 }
                    if !fails { title = "Map" }
                    answer(fails ? .failure(CocoaError(.fileNoSuchFile)) : .success(7))
                },
                frontApp: { [self] in front }, comesToFront: { _ in true }, keyboardApp: { [self] in front }, opener: { [self] _ in isRunning ? 7 : nil },
                view: { [self] _ in Workspace.View(window: nil, title: title) }, hasWindow: { _ in true }, hasToStart: { [self] _ in !isRunning },
                bring: { [self] app in (front, brought) = (app, brought + 1) }
            )
        }
    }

    private static let map = "https://maps.example/dir?to=Bergen"
    private let desk = Desk()
    private lazy var launcher = AppLauncher(workspace: desk.workspace, sleep: { _ in }, sinceInput: { [desk] in desk.sinceInput })

    private func open(_ address: String = map, mayComeForward: Bool = true) async throws -> HandsEffect {
        try await launcher.open(try OpenRequest.reading(address), mayComeForward: mayComeForward, through: InputGate(poster: HandsTestPoster()))
    }

    func testTheStepFindsThePageThere() async throws {
        await launcher.openAhead(Self.map, mayBeSeen: false)
        XCTAssertEqual(desk.opened, ["behind \(Self.map)"])
        XCTAssertEqual(desk.front, 1, "They still look at what they have asked about")
        let effect = try await open()
        XCTAssertEqual(effect, .opened(7))
        XCTAssertEqual(desk.opened.count, 1, "and not a second time")
        XCTAssertEqual([desk.front, pid_t(desk.brought)], [7, 1])
    }

    func testItIsUsedOnceAndOnlyForThatAddress() async throws {
        await launcher.openAhead(Self.map, mayBeSeen: false)
        _ = try await open("https://other.example/")
        XCTAssertEqual(desk.opened.last, "front https://other.example/")
        desk.front = 1
        _ = try await open()
        _ = try await open()
        XCTAssertEqual(desk.opened.filter { $0.hasSuffix(Self.map) }, ["behind \(Self.map)", "front \(Self.map)"])
    }

    /// The early question and the real one both ask for it.
    func testTheSamePageIsNotOpenedAheadTwice() async {
        await launcher.openAhead(Self.map, mayBeSeen: false)
        await launcher.openAhead(Self.map, mayBeSeen: true)
        XCTAssertEqual(desk.opened.count, 1)
    }

    /// Before all of the words are there, nothing changes what they look at.
    func testAPageInFrontOfThemWaitsUntilItMayBeSeen() async throws {
        desk.front = 7
        await launcher.openAhead(Self.map, mayBeSeen: false)
        XCTAssertEqual(desk.opened, [])
        await launcher.openAhead(Self.map, mayBeSeen: true)
        XCTAssertEqual(desk.opened, ["behind \(Self.map)"])
        let effect = try await open()
        XCTAssertEqual(effect, .opened(7))
        XCTAssertEqual([desk.opened.count, desk.brought], [1, 0])
    }

    func testItStaysBehindForSomebodyWhoHasGoneOn() async throws {
        await launcher.openAhead(Self.map, mayBeSeen: false)
        let effect = try await open(mayComeForward: false)
        XCTAssertEqual(effect, .opened(7))
        XCTAssertEqual([desk.front, pid_t(desk.brought)], [1, 0])
        XCTAssertEqual(desk.opened.count, 1)
    }

    /// They may have gone to another tab there.
    func testWhoeverUsesTheBrowserNowGetsItAsEver() async throws {
        await launcher.openAhead(Self.map, mayBeSeen: false)
        (desk.front, desk.sinceInput) = (7, .zero)
        do {
            _ = try await open()
            XCTFail("It has to go into a window of its own, which this Mac does not have")
        } catch HandsFailure.theirWindow {}
    }

    func testABrowserThatHasToStartAndWhatMayNotBeOpenedAreLeftToTheStep() async {
        desk.isRunning = false
        await launcher.openAhead(Self.map, mayBeSeen: true)
        desk.isRunning = true
        for address in ["file:///etc/hosts", "Notes", "mailto", ""] { await launcher.openAhead(address, mayBeSeen: true) }
        XCTAssertEqual(desk.opened, [])
    }

    func testWhatMacOSCouldNotOpenIsOpenedByTheStep() async throws {
        desk.fails = true
        await launcher.openAhead(Self.map, mayBeSeen: false)
        desk.fails = false
        _ = try await open()
        XCTAssertEqual(desk.opened, ["behind \(Self.map)", "front \(Self.map)"])
    }
}
