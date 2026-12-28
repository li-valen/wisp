import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// Whole tasks with an app that takes its time to open, while the person has gone on writing in Pages. Some apps come to the front once they have
/// started, whatever they were asked to do.
@MainActor
final class WholeTaskSlowAppTests: XCTestCase {
    private let area = CGRect(x: 100, y: 100, width: 800, height: 600)
    private let mac = FakeMac()
    private var letter = MacNode(mac: FakeMac(), id: 0), text = MacNode(mac: FakeMac(), id: 0), message = MacNode(mac: FakeMac(), id: 0)

    override func setUp() async throws {
        letter = mac.add("AXTextArea", "Letter", at: area, in: mac.addApp("Pages", "com.apple.iWork.Pages", window: "Letter"))
        text = mac.add("AXTextArea", "Text", at: area, in: mac.addApp("Word", "com.microsoft.Word", window: "Document1"))
        message = mac.add("AXTextArea", "Message", at: area, in: mac.addApp("Slack", "com.tinyspeck.slackmacgap", window: "general"))
        [letter, text, message].forEach(mac.putFocus)
    }

    /// Opens an app behind, which comes forward all the same.
    private struct Pushy: AppOpening {
        let mac: FakeMac
        /// Until it is open, and from then on until it comes forward.
        let start, then: Duration

        func open(_ request: OpenRequest, mayComeForward: Bool, through gate: InputGate) async throws -> HandsEffect {
            guard case let .app(name) = request else { throw HandsFailure.noSuchApp }
            return try await focus(name, mayComeForward: mayComeForward, through: gate)
        }

        func focus(_ name: String, mayComeForward: Bool, through gate: InputGate) async throws -> HandsEffect {
            guard let app = mac.lock.withLock({ mac.apps[name] }) else { throw HandsFailure.noSuchApp }
            try await Task.sleep(for: start)
            if then == .zero { mac.switchTo(name) } else {
                DispatchQueue.global().asyncAfter(deadline: .now() + then / .seconds(1)) { [mac] in mac.switchTo(name) }
            }
            return .opened(app.pid)
        }
    }

    private func task(start: Double, then: Double, _ steps: String, _ happens: @escaping @Sendable (FakeMac) async throws -> Void = { _ in }) async throws -> HandsOutcome {
        let kit = WholeTaskKit(mac, apps: Pushy(mac: mac, start: .seconds(start), then: .seconds(then)), model: ScriptedModel { [mac] turn, _, write in
            guard turn == 1 else { return write("It is there.") }
            mac.personTypes("Dear Ann,")
            write("@do open \"Word\"\n")
            try await happens(mac)
            write(steps + "@do done \"It is there.\"\n")
        })
        return try await kit.run("Write the list in Word")
    }

    func testAnAppThatComesForwardWhenItHasStartedGoesBehindAgain() async throws {
        let outcome = try await task(start: 2.3, then: 0, "@do type \"Milk\"\n")
        mac.personTypes(" see you")
        XCTAssertEqual(outcome, .done("It is there."))
        XCTAssertEqual([mac.value(letter), mac.value(text)], ["Dear Ann, see you", "Milk"])
        XCTAssertEqual(mac.frontName, "Pages")
    }

    /// Also once the task is over: then nobody else would notice.
    func testAnAppThatComesForwardAfterItHasStartedGoesBehindAtOnce() async throws {
        let outcome = try await task(start: 0.1, then: 0.9, "@do type \"Milk\"\n")
        try await Task.sleep(for: .seconds(1))
        mac.personTypes(" see you")
        XCTAssertEqual(outcome, .done("It is there."))
        XCTAssertEqual([mac.value(letter), mac.value(text)], ["Dear Ann, see you", "Milk"])
        XCTAssertEqual(mac.frontName, "Pages")
    }

    /// They have clicked into their letter right before it is opened. That click was not for the app that comes up now.
    func testAClickRightBeforeItIsOpenedIsNoReasonToLetItStay() async throws {
        let letter = letter
        for (start, then) in [(0.05, 0.0), (0.05, 0.2)] {
            let kit = WholeTaskKit(mac, apps: Pushy(mac: mac, start: .seconds(start), then: .seconds(then)), model: ScriptedModel { [mac] _, _, write in
                mac.personClicks(letter)
                write("@do open \"Word\"\n@do done \"It is open.\"\n")
            })
            _ = try await kit.run("Open Word")
            try await Task.sleep(for: .milliseconds(600))
            XCTAssertEqual(mac.frontName, "Pages", "\(then)")
        }
    }

    /// They get back what they had in front last, and not what it was when it began to open.
    func testTheyGetBackWhatTheyHadLast() async throws {
        _ = try await task(start: 0.1, then: 1.2, "") { mac in
            try await Task.sleep(for: .milliseconds(200))
            mac.personGoes(to: "Slack")
        }
        try await Task.sleep(for: .seconds(1.3))
        mac.personTypes("Hello")
        XCTAssertEqual([mac.value(message), mac.value(text)], ["Hello", ""])
        XCTAssertEqual(mac.frontName, "Slack")
    }

    /// Whoever goes to it wants it there.
    func testAnAppThatTheyGoToStays() async throws {
        for start in [0.1, 0.6] {
            mac.bringUp(mac.root(of: letter.id))
            _ = try await task(start: start, then: 9, "") { mac in
                try await Task.sleep(for: .milliseconds(300))
                mac.personGoes(to: "Word")
            }
            try await Task.sleep(for: .seconds(0.8))
            XCTAssertEqual(mac.frontName, "Word", "\(start)")
        }
    }

    /// It has come up in this very moment. The step must not take it for the window in front: what it types would go wherever the keyboard is next.
    func testAStepDoesNotGoByAnAppThatIsAboutToGoBack() async throws {
        let gate = InputGate(poster: mac), field = text, hands = hands { _ in field }
        _ = try await hands.perform(.open("Word"), aim: Aim(), mayTakeFront: false, through: gate)
        mac.work(in: mac.apps["Word"].map { FrontApp(name: $0.name, bundleID: $0.bundleID, pid: $0.pid) }, window: nil)
        for step in [HandCommand.type(text: "Milk"), .focus(app: "Word")] {
            mac.switchTo("Word")
            _ = try await hands.perform(step, aim: Aim(), mayTakeFront: false, through: gate)
            XCTAssertEqual(mac.frontName, "Pages", "\(step)")
        }
        XCTAssertEqual([mac.value(letter), mac.value(text)], ["", "Milk"])
        XCTAssertEqual(mac.postedToScreen, [])
    }

    private func hands(_ node: @escaping @Sendable (ElementID) async -> MacNode?) -> MacHands<FakeMac> {
        MacHands(
            desktop: mac, node: node, apps: Pushy(mac: mac, start: .zero, then: .seconds(9)), fronts: mac.fronts, lender: mac.lender,
            pauseInputMethod: { nil }
        )
    }

    /// A step in front brings up the very app that was opened behind a moment ago. Now it is wanted there.
    func testWhatAStepInFrontBringsUpStaysThere() async throws {
        let button = mac.add("AXButton", "Show the text", at: CGRect(x: 100, y: 20, width: 120, height: 24), in: MacNode(mac: mac, id: mac.root(of: message.id))) {
            $0.act = { $0.switchTo("Word") }
        }
        let gate = InputGate(poster: mac), hands = hands { _ in button }
        _ = try await hands.perform(.open("Word"), aim: Aim(), mayTakeFront: false, through: gate)
        mac.bringUp(mac.root(of: message.id))
        try await Task.sleep(for: .milliseconds(100))
        _ = try await hands.perform(.click(.element(ElementID(1))), aim: Aim(point: CGPoint(x: 160, y: 32)), mayTakeFront: true, through: gate)
        XCTAssertEqual(mac.frontName, "Word")
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(mac.frontName, "Word")
    }
}
