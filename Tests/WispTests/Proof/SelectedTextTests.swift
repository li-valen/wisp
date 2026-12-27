import ApplicationServices
import XCTest
@testable import Wisp

/// What may be taken from the app in front, and how long that may take. No real app is asked.
final class SelectedTextTests: XCTestCase {
    private func field(_ role: String?, _ subrole: String? = nil, selection: String? = "Let T be linear.") -> [String: String] {
        [kAXRoleAttribute: role, kAXSubroleAttribute: subrole, kAXSelectedTextAttribute: selection].compactMapValues { $0 }
    }

    func testASelectionIsRead() {
        XCTAssertEqual(SelectedText.selection { self.field(kAXTextAreaRole)[$0] }, "Let T be linear.")
        XCTAssertNil(SelectedText.selection { self.field(kAXTextAreaRole, selection: nil)[$0] })
    }

    func testAPasswordFieldIsNotEvenAsked() {
        for field in [field(kAXTextFieldRole, kAXSecureTextFieldSubrole), field(kAXSecureTextFieldSubrole), field(nil)] {
            var asked: [String] = []
            XCTAssertNil(SelectedText.selection { asked += [$0]; return field[$0] })
            XCTAssertFalse(asked.contains(kAXSelectedTextAttribute))
        }
    }

    func testNothingButSpacesIsNoSelection() {
        XCTAssertNil(SelectedText(nil))
        XCTAssertNil(SelectedText(""))
        XCTAssertNil(SelectedText(" \n\t "))
        XCTAssertEqual(SelectedText("\n Let $T$ be linear. \n")?.text, "Let $T$ be linear.")
    }

    func testALongSelectionIsCut() throws {
        let whole = try XCTUnwrap(SelectedText(String(repeating: "x", count: 6000)))
        XCTAssertEqual([whole.text.count, whole.isCut ? 1 : 0], [6000, 0])
        let cut = try XCTUnwrap(SelectedText(String(repeating: "x", count: 6001)))
        XCTAssertEqual([cut.text.count, cut.isCut ? 1 : 0], [6000, 1])
    }

    func testASlowAppIsNotWaitedFor() async {
        let started = ContinuousClock.now
        let text = await SelectedText.within(.milliseconds(100)) {
            Thread.sleep(forTimeInterval: 1)
            return "late"
        }
        XCTAssertNil(text)
        XCTAssertLessThan(started.duration(to: .now), .milliseconds(200))
        let quick = await SelectedText.within(.milliseconds(100)) { "there" }
        XCTAssertEqual(quick, "there")
    }
}
