import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// An app that somebody has asked for and that only comes up once they have gone on with something else. It starts behind and is called to the front
/// (`FrontCalls`), and a slow one may only get round to that seconds later.
@MainActor
final class LateOpeningTests: XCTestCase {
    private let mac = FakeMac()

    override func setUp() async throws {
        for (name, id) in [("Pages", "com.apple.iWork.Pages"), ("Word", "com.microsoft.Word")] {
            mac.putFocus(on: mac.add("AXTextArea", name, at: CGRect(x: 100, y: 100, width: 800, height: 600), in: mac.addApp(name, id, window: name)))
        }
    }

    /// Is open after a moment, and comes forward by itself another moment later.
    private struct Slow: AppOpening {
        let mac: FakeMac
        let open: Duration, comes: Duration?

        func open(_ request: OpenRequest, mayComeForward: Bool, through gate: InputGate) async throws -> HandsEffect {
            try await Task.sleep(for: open)
            guard let app = mac.lock.withLock({ mac.apps["Word"] }) else { throw HandsFailure.noSuchApp }
            if let comes { _ = Task { [mac] in try await Task.sleep(for: comes); mac.switchTo("Word") } }
            return .opened(app.pid)
        }

        func focus(_ name: String, mayComeForward: Bool, through gate: InputGate) async throws -> HandsEffect {
            try await open(.app(name), mayComeForward: mayComeForward, through: gate)
        }
    }

    private func hands(open: Double = 0.1, comes: Double?) -> MacHands<FakeMac> {
        MacHands(
            desktop: mac, node: { _ in nil }, apps: Slow(mac: mac, open: .seconds(open), comes: comes.map { .seconds($0) }), fronts: mac.fronts, lender: mac.lender,
            pauseInputMethod: { nil }
        )
    }

    private func opens(_ hands: MacHands<FakeMac>) async throws {
        _ = try await hands.perform(.open("Word"), aim: Aim(), mayTakeFront: true, through: InputGate(poster: mac))
    }

    func testItStaysForSomebodyWhoStillWaits() async throws {
        try await opens(hands(comes: 0.3))
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(mac.frontName, "Word")
    }

    func testItGoesBackIfTheyHaveBegunToWrite() async throws {
        try await opens(hands(comes: 0.6))
        mac.personTypes("Dear Ann")
        try await Task.sleep(for: .milliseconds(1_100))
        mac.personTypes(", hello")
        XCTAssertEqual(mac.frontName, "Pages")
        XCTAssertEqual(mac.items.values.first { $0.title == "Pages" && $0.role == "AXTextArea" }?.value, "Dear Ann, hello")
    }

    func testItStaysIfTheyGoThereThemselves() async throws {
        try await opens(hands(comes: nil))
        mac.personTypes("Dear Ann")
        mac.personGoes(to: "Word")
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(mac.frontName, "Word")
    }

    /// It was opened for somebody who waited for it then, so nothing had said yet that it would stay behind.
    func testSomebodyWhoGoesOnWhileItOpensHearsWhereItIs() async throws {
        let mac = mac
        let kit = WholeTaskKit(mac, apps: Slow(mac: mac, open: .milliseconds(400), comes: nil), model: ScriptedModel { _, _, write in
            write("@do open \"Word\"\n@do done \"It is open.\"\n")
        })
        let typing = Task {
            try await Task.sleep(for: .milliseconds(200))
            mac.personTypes("Dear Ann")
        }
        _ = try await kit.run("Open Word")
        try await typing.value
        XCTAssertEqual(kit.stage.behind, ["Word"])
        XCTAssertEqual(mac.frontName, "Pages")
    }

    /// The task has opened it behind a moment ago, and now they name it with the keys held.
    func testWhatTheyNameMayStay() async throws {
        let hands = hands(comes: nil)
        _ = try await hands.perform(.open("Word"), aim: Aim(), mayTakeFront: false, through: InputGate(poster: mac))
        hands.mayStay()
        mac.switchTo("Word")
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(mac.frontName, "Word")
    }
}
