import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// Steps for somebody who must not touch one app, with the real reader and hands on a made-up Mac: Notes is in front, and Claude Code asks its
/// questions in a window beside it.
@MainActor
final class GuardOnMacTests: XCTestCase {
    private let mac = FakeMac()
    private let pressed = CallNotes()
    private let stage = MacStage()
    private lazy var reader = ElementReader(desktop: mac)
    private lazy var own: OwnSteps = {
        let reader = reader
        return OwnSteps(tools: HandsTools(
            listing: reader, hands: MacHands(desktop: mac, node: { await reader.node(for: $0) }, apps: mac, pauseInputMethod: { nil }),
            settling: ScreenSettler(events: MacEvents(mac: mac)), watcher: MacWatcher(), poster: mac, person: mac.person
        ).guarded { _, aim, others in
            guard let others = await others() else { return .system("unknown") }
            let apps = others + [aim.context.app].compactMap { $0 }
            return apps.contains { $0.bundleID == "com.microsoft.VSCode" } ? .system("not there") : nil
        }, stage: stage, isTask: true)
    }()
    private static let besides = CGRect(x: 1210, y: 0, width: 380, height: 900)
    private var notes: MacNode!

    override func setUp() async throws {
        notes = mac.addApp("Notes", "com.apple.Notes", window: "Groceries")
        mac.addApp("Code", "com.microsoft.VSCode", window: "claude")
        let window = mac.openWindow("claude 2", in: "Code", at: Self.besides)
        button("Yes", in: window, at: CGRect(x: 1300, y: 100, width: 80, height: 24))
        button("New Note", in: notes, at: CGRect(x: 300, y: 100, width: 80, height: 24))
    }

    private func button(_ title: String, in window: MacNode, at frame: CGRect) {
        mac.add("AXButton", title, at: frame, in: window) { [pressed] in $0.act = { _ in pressed.all.append(title) } }
    }

    /// Nil if it was done.
    private func trouble(_ lines: String...) async throws -> HandsFailure? {
        let seen = ScreenLook(pictures: NoCamera.pictures, screens: [FakeMac.screen], list: try await reader.list(in: nil)).withoutPictures
        XCTAssertEqual(seen.list.app?.name, "Notes")
        let steps = try HandLine.steps(in: lines)
        do {
            let end = try await own.run(on: seen.screens, seen: seen, asksBeforeRisky: true) { _ in steps }
            XCTAssertEqual(end, .done(""))
            return nil
        } catch let failure as HandsFailure { return failure }
    }

    func testAPixelOnTheWindowBesideIsRefused() async throws {
        for line in ["click 1340 112", "double 1340 112", "right 1340 112", "type 1340 112 \"yes\""] {
            let trouble = try await trouble(line)
            XCTAssertEqual(trouble, .system("not there"), line)
        }
        XCTAssertEqual(pressed.all, [])
        XCTAssertEqual(mac.posted, [], "Nothing at all has happened")
        let done = try await trouble("click 340 112")
        XCTAssertNil(done, "In Notes it works as ever")
        XCTAssertEqual(pressed.all, ["New Note"])
    }

    func testNeitherEndOfADragIsThere() async throws {
        for line in ["drag 340 400 1340 112", "drag 1340 112 340 400"] {
            let trouble = try await trouble(line)
            XCTAssertEqual(trouble, .system("not there"), line)
        }
        XCTAssertEqual(mac.posted, [])
        let done = try await trouble("drag 340 400 340 500")
        XCTAssertNil(done)
    }

    /// Such as the window of a terminal that comes down over every app and takes the keyboard.
    func testKeysDoNotGoToAPanelOverTheAppInFront() async throws {
        mac.putFocus(on: mac.add("AXTextArea", "Note", at: CGRect(x: 100, y: 300, width: 900, height: 400), in: notes))
        mac.panelWithKeys = "Code"
        for line in ["type \"yes\\n\"", "key 1"] {
            let trouble = try await trouble(line)
            XCTAssertEqual(trouble, .system("not there"), line)
        }
        XCTAssertEqual(mac.posted, [])
        mac.panelWithKeys = nil
        let done = try await trouble("type \"Milk\"")
        XCTAssertNil(done)
    }

    /// The person stays where Claude Code runs, and the step is sent to Notes alone, whatever lies over it.
    func testAWindowThatIsCoveredByItCanStillBeUsed() async throws {
        let seen = ScreenLook(pictures: NoCamera.pictures, screens: [FakeMac.screen], list: try await reader.list(in: nil)).withoutPictures
        let id = try XCTUnwrap(seen.list.elements.first { $0.name == "New Note" }?.id)
        mac.personGoes(to: "Code")
        let steps = try HandLine.steps(in: ["click \(id)"])
        let end = try await own.run(on: seen.screens, seen: seen, asksBeforeRisky: true) { _ in steps }
        XCTAssertEqual(end, .done(""))
        XCTAssertEqual(pressed.all, ["New Note"])
    }

    /// Only the order of the windows is read, as before each click by pixel.
    func testTheRealScreenSaysWhoseWindowsAreThere() throws {
        let desktop = MacDesktop()
        guard let place = WindowOrder.windows().first(where: { $0.layer == 0 && $0.opacity > 0 }) else { throw XCTSkip("No window is open") }
        let apps = try XCTUnwrap(desktop.apps(at: [CGPoint(x: place.frame.midX, y: place.frame.midY)]))
        XCTAssertTrue(apps.contains { $0.pid == place.app }, "The one in front is on top there")
        XCTAssertEqual(desktop.apps(at: [CGPoint(x: -100_000, y: -100_000)]), [], "Nobody is there, which is not the same as nobody knows")
    }

    func testWhenNobodyKnowsWhoseWindowIsThereNothingIsClicked() async throws {
        mac.isWindowServerDeaf = true
        let trouble = try await trouble("click 340 112")
        XCTAssertEqual(trouble, .system("unknown"))
        XCTAssertEqual(pressed.all, [])
    }
}
