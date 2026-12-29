import CoreGraphics
import XCTest
@testable import WispHandsCore

final class ReflexGuardTests: XCTestCase {
    private func list(_ names: [String], title: String = "Game", kind: ElementKind = .button) -> ElementList {
        ElementList(app: FrontApp(name: "Chrome", bundleID: "com.google.Chrome", window: title), elements: names.enumerated().map {
            ScreenElement(id: ElementID($0 + 1), kind: kind, name: $1, frame: CGRect(x: 100 * $0, y: 100, width: 80, height: 30))
        })
    }

    func testNothingBeginsWhereSomebodyHasToBeHuman() {
        for title in ["Just a moment... Security check", "reCAPTCHA", "hCaptcha challenge", "Sicherheitsüberprüfung"] { XCTAssertEqual(ReflexGuard.refusal(in: list(["Start"], title: title)), .human, title) }
        for words in ["I'm not a robot", "Verify you are human", "Ich bin kein Roboter", "Je ne suis pas un robot", "我不是机器人"] { XCTAssertEqual(ReflexGuard.refusal(in: list([words])), .human, words) }
        XCTAssertEqual(ReflexGuard.refusal(in: list(["Start"]), words: ["Select all images with buses"]), .human)
        XCTAssertNil(ReflexGuard.refusal(in: list(["Start", "Robot vacuum"], title: "Human Benchmark")))
    }

    func testNothingBeginsWhereSomethingIsPaidFor() {
        for name in ["Pay now", "Buy now", "Place order", "Jetzt bezahlen", "立即支付"] { XCTAssertEqual(ReflexGuard.refusal(in: list(["Start", name])), .pays, name) }
        XCTAssertNil(ReflexGuard.refusal(in: list(["Start", "Play", "Next"])))
    }

    func testNorAgainstOthersInAQueue() {
        XCTAssertEqual(ReflexGuard.refusal(in: list(["Join"], title: "Aurora live"), words: ["Tickets left: 12", "€ 89.00"]), .queue)
        XCTAssertEqual(ReflexGuard.refusal(in: list(["Join"]), words: ["You are in the queue", "$40"]), .queue)
        XCTAssertNil(ReflexGuard.refusal(in: list(["9:30", "10:15"], title: "Appointments"), words: ["Take a free slot"]))
    }

    func testOnlyWhatLiesInTheAreaCounts() {
        XCTAssertNil(ReflexGuard.refusal(in: list(["Start", "Buy now"]), area: CGRect(x: 0, y: 0, width: 90, height: 400)))
    }

    func testWhatSendsDeletesOrSignsInIsOutOfBounds() {
        let places = ReflexGuard.outOfBounds(in: list(["Start", "Send", "Delete forever", "Sign in", "Next"]))
        XCTAssertEqual(places, [100, 200, 300].map { CGRect(x: $0 - 6, y: 94, width: 92, height: 42) })
        XCTAssertEqual(ReflexGuard.outOfBounds(in: list([""], kind: .password)).count, 1)
    }

    func testNeitherIsWhatBeginsAPurchaseOrAgrees() {
        for name in ["Add to cart", "In den Warenkorb", "Checkout", "Place bet", "Continue as Maria", "Authorize app", "I agree", "Accept all", "Delete", "Remove"] {
            XCTAssertEqual(ReflexGuard.outOfBounds(in: list([name])).count, 1, name)
            XCTAssertEqual(ReflexGuard.refusal(ofPressing: name, in: nil), .risky(nil), name)
        }
        for name in ["Start", "Next", "Continue", "Skip ad", "Accept", "Book 10:30", "Undo", "Cart"] { XCTAssertNil(ReflexGuard.refusal(ofPressing: name, in: nil), name) }
    }

    func testKnowsOtherChecksForPeople() {
        for words in ["Press & Hold to confirm you are a human (and not a bot).", "I'm not a bot", "Are you human?", "Slide to verify", "Type the characters you see in this image"] {
            XCTAssertEqual(ReflexGuard.refusal(in: list(["Start"]), words: [words]), .human, words)
        }
        for words in ["Human Benchmark", "Are you smarter than a chimpanzee?", "Press and hold the space bar"] { XCTAssertNil(ReflexGuard.refusal(in: list(["Start"]), words: [words]), words) }
    }

    func testAReturnIsJudgedByWhatHasTheFocus() {
        let chrome = FrontApp(name: "Chrome", bundleID: "com.google.Chrome", window: "Type along"), slack = FrontApp(name: "Slack", bundleID: "com.tinyspeck.slackmacgap", window: "general")
        let enter = KeyChord(.named(.enter))
        XCTAssertNil(ReflexGuard.refusal(ofPressing: enter, in: ActionContext(app: chrome, kind: .field, name: "Word"), hasTyped: true))
        XCTAssertEqual(ReflexGuard.refusal(ofPressing: enter, in: ActionContext(app: slack, kind: .area, name: "Message general"), hasTyped: true), .risky(.send))
        XCTAssertEqual(ReflexGuard.refusal(ofPressing: enter, in: ActionContext(app: chrome, kind: .field, name: "Street", hasPersonalDetails: true), hasTyped: true), .risky(.submit))
        XCTAssertEqual(ReflexGuard.refusal(ofPressing: enter, in: ActionContext(app: chrome, kind: .password), hasTyped: false), .risky(nil))
        XCTAssertEqual(ReflexGuard.refusal(ofPressing: KeyChord(.named(.space)), in: ActionContext(app: chrome, kind: .button, name: "Buy now"), hasTyped: false), .risky(.pay))
    }
}
