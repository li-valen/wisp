import XCTest
@testable import WispHandsCore

/// Lines that name something which is not there yet.
final class NamedStepTests: XCTestCase {
    private func command(_ line: String) -> HandCommand? { HandLine.step(in: "@do " + line)?.command }

    func testANameStandsWhereANumberCould() {
        XCTAssertEqual(command(#"click "Sound""#), .click(.named("Sound")))
        XCTAssertEqual(command(#"double "Report.pdf""#), .click(.named("Report.pdf"), .double))
        XCTAssertEqual(command(#"right "Report.pdf""#), .click(.named("Report.pdf"), .right))
        XCTAssertEqual(command(#"type "Message" "Hi\n""#), .type(text: "Hi\n", into: .named("Message")))
        XCTAssertEqual(command(#"type "Name" """#), .type(text: "", into: .named("Name")))
        XCTAssertEqual(command(#"scroll "Sidebar" down 3"#), .scroll(.down, steps: 3, at: .named("Sidebar")))
        XCTAssertEqual(HandLine.step(in: #"@do click "Delete" deletes"#), HandStep(.click(.named("Delete")), risk: .delete))
    }

    func testWhatWasRightBeforeIsTheSame() {
        XCTAssertEqual(command(#"type "Milk""#), .type(text: "Milk"))
        XCTAssertEqual(command(#"type e5 "Milk""#), .type(text: "Milk", into: .element(ElementID(5))))
        XCTAssertEqual(command("click e5"), .click(.element(ElementID(5))))
    }

    func testWhatIsNoNameIsRefused() {
        for line in [#"click """#, #"click "  ""#, #"click "a\nb""#, #"click "Sound" "Alert""#, #"drag "A" "B""#, #"type "" "Milk""#, #"type "A" "B" "C""#, #"type """#] { XCTAssertNil(command(line), line) }
        XCTAssertNil(command("click \"\(String(repeating: "a", count: LineLimits.nameCharacters + 1))\""))
    }

    func testAStepKeepsAllButTheName() {
        let five = ElementID(5)
        XCTAssertEqual(HandCommand.click(.named("Sound"), .double).aimed(at: five), .click(.element(five), .double))
        XCTAssertEqual(HandCommand.type(text: "Hi", into: .named("Message")).aimed(at: five), .type(text: "Hi", into: .element(five)))
        XCTAssertEqual(HandCommand.scroll(.up, steps: 2, at: .named("List")).aimed(at: five), .scroll(.up, steps: 2, at: .element(five)))
        XCTAssertEqual(HandCommand.key(KeyChord(.named(.enter))).aimed(at: five), .key(KeyChord(.named(.enter))))
    }
}
