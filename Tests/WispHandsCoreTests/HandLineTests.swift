import XCTest
@testable import WispHandsCore

final class HandLineTests: XCTestCase {
    private let pixel = HandTarget.pixel(PicturePixel(x: 640, y: 312))
    private let element = HandTarget.element(ElementID(12))

    func testReadsEveryVerb() {
        let lines: [(String, HandCommand)] = [
            ("click e12", .click(element)),
            ("click 640 312", .click(pixel)),
            ("double e12", .click(element, .double)),
            ("right 640 312 s2", .click(.pixel(PicturePixel(x: 640, y: 312, screen: 2)), .right)),
            ("type \"text\"", .type(text: "text")),
            ("type e12 \"text\"", .type(text: "text", into: element)),
            ("type 640 312 \"text\"", .type(text: "text", into: pixel)),
            ("type e12 \"\"", .type(text: "", into: element)),
            ("key cmd+s", .key(KeyChord(.character("s"), .command))),
            ("key down 3", .key(KeyChord(.named(.down)), times: 3)),
            ("key 3 2", .key(KeyChord(.character("3")), times: 2)),
            ("open \"Notes\"", .open("Notes")),
            ("open \"https://example.com/a?b=c\"", .open("https://example.com/a?b=c")),
            ("scroll down", .scroll(.down)),
            ("scroll up 12", .scroll(.up, steps: 12)),
            ("scroll e12 left 1", .scroll(.left, steps: 1, at: element)),
            ("scroll 640 312 right", .scroll(.right, at: pixel)),
            ("drag e12 640 312", .drag(from: element, to: pixel)),
            ("wait", .wait()),
            ("wait 2", .wait(seconds: 2)),
            ("wait 0.5", .wait(seconds: 0.5)),
            ("menu \"File > Save\"", .menu(["File", "Save"])),
            ("menu \"File>Export As >  PDF…\"", .menu(["File", "Export As", "PDF…"])),
            ("focus \"Notes\"", .focus(app: "Notes")),
            ("done \"All set.\"", .done("All set.")), ("done \"\"", .done("")), ("done", .done("")),
        ]
        for (line, command) in lines {
            XCTAssertEqual(HandLine.step(in: "@do \(line)"), HandStep(command), line)
        }
    }

    func testCaseAndExtraBlanksDoNotMatter() {
        XCTAssertEqual(HandLine.step(in: "  @do\tCLICK   E12 \r"), HandStep(.click(element)))
        XCTAssertEqual(HandLine.step(in: "@do Scroll 640 312 S2 Down 5"),
                       HandStep(.scroll(.down, steps: 5, at: .pixel(PicturePixel(x: 640, y: 312, screen: 2)))))
        XCTAssertEqual(HandLine.step(in: "@do Key Cmd+Shift+S"), HandStep(.key(KeyChord(.character("s"), [.command, .shift]))))
        XCTAssertEqual(HandLine.step(in: "@do open \"NOTES\""), HandStep(.open("NOTES")), "text keeps its case")
    }

    /// The element list writes a place as 132,310, so it will be copied like that.
    func testAPlaceMayHaveAComma() {
        for place in ["640,312", "640, 312"] {
            XCTAssertEqual(HandLine.step(in: "@do click \(place)"), HandStep(.click(pixel)), place)
        }
        for place in ["640,", ",312", "640,312,5", "640 ,312", ","] {
            XCTAssertNil(HandLine.step(in: "@do click \(place)"), place)
        }
    }

    func testTheScreenAtTheEndOfADragCountsForBothEnds() {
        func drag(_ line: String) -> [Int]? {
            guard case let .drag(from, to)? = HandLine.step(in: "@do drag \(line)")?.command else { return nil }
            return [from, to].compactMap { target in
                guard case let .pixel(pixel) = target else { return nil }
                return pixel.screen
            }
        }
        XCTAssertEqual(drag("1 2 3 4"), [1, 1])
        XCTAssertEqual(drag("1 2 3 4 s2"), [2, 2])
        XCTAssertEqual(drag("1 2 s1 3 4 s2"), [1, 2])
        XCTAssertEqual(drag("1 2 s2 3 4"), [2, 1])
        XCTAssertEqual(drag("e5 3 4 s2"), [2])
        XCTAssertEqual(drag("1 2 e5 s2"), [2])
        XCTAssertEqual(drag("1 2 s3 e5"), [3])
        XCTAssertNil(drag("1 2 s3 e5 s2"))
        XCTAssertNil(drag("e5 e6 s2"))
    }

    func testTheLastWordSaysWhatTheStepDoes() {
        for risk in Risk.allCases {
            XCTAssertEqual(HandLine.step(in: "@do click e12 \(risk.rawValue)"), HandStep(.click(element), risk: risk))
            XCTAssertEqual(HandLine.step(in: "@do type \"a\\n\" \(risk.rawValue)"), HandStep(.type(text: "a\n"), risk: risk))
        }
        XCTAssertEqual(HandLine.step(in: "@do key return Sends")?.risk, .send)
        XCTAssertEqual(HandLine.step(in: "@do type \"it sends\"")?.risk, nil, "inside the quotes it is text")
        for line in ["click e12 sends pays", "click e12 send", "click e12 sends.", "click sends e12", "sends"] {
            XCTAssertNil(HandLine.step(in: "@do \(line)"), line)
        }
    }

    func testEscapes() {
        func typed(_ quoted: String) -> String? {
            guard case let .type(text, nil)? = HandLine.step(in: "@do type \"\(quoted)\"")?.command else { return nil }
            return text
        }
        XCTAssertEqual(typed(#"a \"b\" \\ c\nd\te"#), "a \"b\" \\ c\nd\te")
        XCTAssertEqual(typed(#"C:\Users\\new \r \0 \u0041"#), #"C:\Users\new \r \0 \u0041"#)
        XCTAssertEqual(typed(#"\\n"#), #"\n"#, "an escaped backslash does not escape what follows")
        XCTAssertEqual(typed("a\tb"), "a\tb")
        XCTAssertEqual(typed("“quoted” 日本語 👩‍👩‍👧"), "“quoted” 日本語 👩‍👩‍👧")
        XCTAssertEqual(typed("\u{301}x"), "\u{301}x", "a mark after the quote does not hide the quote")
        XCTAssertNil(typed(#"never closed\"#))
    }

    func testControlCharactersAreRefused() {
        for scalar in ["\u{0}", "\u{1B}", "\u{7F}", "\u{85}", "\u{2028}", "\u{2029}", "\u{B}", "\r", "\n"] {
            XCTAssertNil(HandLine.step(in: "@do type \"a\(scalar)b\""), scalar.debugDescription)
        }
    }

    func testTooLittleOrTooMuchIsRefused() {
        let lines = [
            "", "click", "click e12 e13", "click e12 s2", "click 640", "click 640 312 5", "click \"Send\" \"Now\"", "click e0",
            "click e12\"x\"", "click -5 3", "click +5 3", "click nan 3", "click inf 3", "click 0x10 3", "click 1e3 3",
            "click ٣ 4", "click . 4", "click 640 312 s0", "click 640 312 s17", "click 640 312 s", "click 640 312 s+2",
            "type", "type text", "type \"\"", "type e12", "type \"a\" e12", "type \"a\"\"b\"", "type \"a\"b", "type e12\"a\"", "type \"a\"sends",
            "key", "key cmd", "key foo", "key \"cmd+s\"", "key cmd+s 0", "key cmd+s 1.5", "key cmd+s x",
            "open", "open Notes", "open \"\"", "open \"  \"", "open \"a\\nb\"", "open \"a\" \"b\"",
            "scroll", "scroll 5", "scroll down 0", "scroll down e12", "scroll sideways 3", "scroll e12",
            "drag e12", "drag 1 2 3", "drag e1 e2 e3", "wait -1", "wait 2 3", "wait soon",
            "menu", "menu \"\"", "menu \">\"", "menu \"File >\"", "menu \"File > > Save\"", "menu \"a>b>c>d>e>f>g\"",
            "focus \"\"", "focus Notes", "done All set", "fly e12", "do click e1", "move 1 2",
        ]
        for line in lines {
            XCTAssertNil(HandLine.step(in: "@do \(line)"), line)
        }
        for line in ["", "click e12", "@doclick e12", "@dot e12", "do click e12", "\"@do\" click e12"] {
            XCTAssertNil(HandLine.step(in: line), line)
        }
    }

    /// Refusing "wait 30" would lose the rest of the reply, and what was meant is clear.
    func testTooManyIsTheMost() {
        let lines: [(String, HandCommand)] = [
            ("wait 30", .wait(seconds: 10)), ("wait 10.1", .wait(seconds: 10)), ("scroll down 400", .scroll(.down, steps: 50)),
            ("key down 51", .key(KeyChord(.named(.down)), times: 50)),
        ]
        for (line, command) in lines { XCTAssertEqual(HandLine.step(in: "@do \(line)"), HandStep(command), line) }
        XCTAssertNil(HandLine.step(in: "@do key down 99999999999999999999"), "no number at all")
    }

    func testALineCanSayThatItIsSafe() {
        XCTAssertEqual(HandLine.step(in: "@do click e12 safe"), HandStep(.click(element), isSafe: true))
        XCTAssertEqual(HandLine.step(in: "@do type \"safe\""), HandStep(.type(text: "safe")))
        for line in ["click e12 safe sends", "click e12 sends safe", "click safe e12", "safe"] { XCTAssertNil(HandLine.step(in: "@do \(line)"), line) }
    }

    func testLimitsOnLength() {
        func text(_ count: Int) -> String { String(repeating: "x", count: count) }
        let limits: [(String, Int)] = [
            ("type ", LineLimits.typedCharacters), ("open ", LineLimits.nameCharacters), ("focus ", LineLimits.nameCharacters),
            ("menu ", LineLimits.nameCharacters),
        ]
        for (verb, limit) in limits {
            XCTAssertNotNil(HandLine.step(in: "@do \(verb)\"\(text(limit))\""), verb)
            XCTAssertNil(HandLine.step(in: "@do \(verb)\"\(text(limit + 1))\""), verb)
        }
        XCTAssertNotNil(HandLine.step(in: "@do open \"https://\(text(LineLimits.urlCharacters - 8))\""))
        XCTAssertNil(HandLine.step(in: "@do open \"https://\(text(LineLimits.urlCharacters - 7))\""))
        XCTAssertNil(HandLine.step(in: "@do type \"a\"" + String(repeating: " ", count: LineLimits.bytes)))
        XCTAssertNil(HandLine.step(in: "@do click \(String(repeating: "9", count: 400)) 1"), "an endless number")
    }

    func testTheResultIsOneLineToSay() {
        XCTAssertEqual(HandLine.step(in: "@do done \" Your list\\n@clear is\\tready. \""), HandStep(.done("Your list @clear is ready.")))
    }
}
