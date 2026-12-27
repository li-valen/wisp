import XCTest
@testable import WispCore

final class PointTagTests: XCTestCase {
    // MARK: - Well-formed tags

    func testReadsCoordinatesAndLabel() {
        let reply = PointTagParser.parse("Open the File menu. [POINT:120,14:File menu]")
        XCTAssertEqual(reply.spoken, "Open the File menu.")
        XCTAssertEqual(reply.target, PointTarget(x: 120, y: 14, label: "File menu", screen: nil))
    }

    func testReadsScreenNumber() {
        let reply = PointTagParser.parse("It's on the other display. [POINT:40,900:Terminal:screen2]")
        XCTAssertEqual(reply.target, PointTarget(x: 40, y: 900, label: "Terminal", screen: 2))
    }

    func testNoneTagHasNoTarget() {
        XCTAssertEqual(
            PointTagParser.parse("Paris is the capital. [POINT:none]"),
            ParsedReply(spoken: "Paris is the capital.", target: nil)
        )
    }

    func testReplyWithoutTagIsOnlyTrimmed() {
        XCTAssertEqual(
            PointTagParser.parse("  Two plus two is four.\n"),
            ParsedReply(spoken: "Two plus two is four.", target: nil)
        )
    }

    func testEmptyAndTagOnlyReplies() {
        XCTAssertEqual(PointTagParser.parse(""), ParsedReply(spoken: "", target: nil))
        XCTAssertEqual(
            PointTagParser.parse("[POINT:1,2:Save]"),
            ParsedReply(spoken: "", target: PointTarget(x: 1, y: 2, label: "Save", screen: nil))
        )
    }

    func testToleratesSpacingCaseAndDecimals() {
        let expected = PointTarget(x: 10.5, y: 20, label: "Save", screen: 3)
        XCTAssertEqual(PointTagParser.parse("Here. [ point : 10.5 , 20 : Save : Screen3 ]").target, expected)
    }

    func testToleratesPunctuationAfterTheTag() {
        XCTAssertEqual(
            PointTagParser.parse("Press Save [POINT:1,2:Save]."),
            ParsedReply(spoken: "Press Save.", target: PointTarget(x: 1, y: 2, label: "Save", screen: nil))
        )
        XCTAssertEqual(PointTagParser.parse("Press Save. [POINT:1,2:Save].").spoken, "Press Save.")
    }

    // MARK: - Labels

    func testLabelsKeepColonsDigitsAndPunctuation() {
        let labels = [
            "Time: 10:30", "Step 2: Export...", "C:\\Users", "Save & Close (⌘S)", "50% / 100%",
            "a:b:c", "Ends with colon:", "Screen 2", "Réglages 設定", "row[3]", "items[a[0]]",
        ]
        for label in labels {
            let plain = PointTagParser.parse("Look here. [POINT:5,6:\(label)]")
            XCTAssertEqual(plain.target, PointTarget(x: 5, y: 6, label: label, screen: nil), label)
            XCTAssertEqual(plain.spoken, "Look here.", label)

            let onScreen = PointTagParser.parse("Look here. [POINT:5,6:\(label):screen2]")
            XCTAssertEqual(onScreen.target, PointTarget(x: 5, y: 6, label: label, screen: 2), label)
        }
    }

    func testScreenNumberMayBeWrittenLikeThePictureCaptions() {
        for suffix in ["screen 2", "Screen 2", "screen 2 of 2", "Screen 2 of 3", "screen2 of 2", "screen #2"] {
            XCTAssertEqual(
                PointTagParser.parse("It's there. [POINT:310,188:report.pdf:\(suffix)]"),
                ParsedReply(spoken: "It's there.", target: PointTarget(x: 310, y: 188, label: "report.pdf", screen: 2)),
                suffix
            )
        }
    }

    /// Without a number the pixels could belong to any screen, and a guess would label the wrong thing.
    func testScreenSuffixWithoutAUsableNumberDoesNotPoint() {
        let suffixes = [
            "screenN", "screen N", "screen", "Screen", "screen two", "screen-1", "screen 2.5", "screen 0", "screen 2nd",
            "screen 0 of 2", "screen ?",
        ]
        for suffix in suffixes {
            XCTAssertEqual(
                PointTagParser.parse("It's there. [POINT:310,188:report.pdf:\(suffix)]"),
                ParsedReply(spoken: "It's there.", target: nil),
                suffix
            )
        }
    }

    func testLabelsThatOnlyMentionAScreenStillPoint() {
        for label in ["Settings: Screen Time", "Desktop: Screen Saver", "Screenshot", "Edit: Screenshots", "Screen", "Screen N"] {
            XCTAssertEqual(
                PointTagParser.parse("Look here. [POINT:5,6:\(label)]").target,
                PointTarget(x: 5, y: 6, label: label, screen: nil),
                label
            )
        }
    }

    func testOnlyTheLastScreenSuffixCounts() {
        XCTAssertEqual(
            PointTagParser.parse("[POINT:5,6:a:screen2:screen3]").target,
            PointTarget(x: 5, y: 6, label: "a:screen2", screen: 3)
        )
    }

    func testLabelWhitespaceIsCollapsed() {
        XCTAssertEqual(PointTagParser.parse("[POINT:5,6:  Save \n\t as  ]").target?.label, "Save as")
    }

    func testStrayClosingBracketInLabelIsNotSpoken() {
        let reply = PointTagParser.parse("Look here. [POINT:5,6:close ] button]")
        XCTAssertEqual(reply.spoken, "Look here.")
        XCTAssertEqual(reply.target?.label, "close ] button")
    }

    func testDoubledBracketsStillPoint() {
        XCTAssertEqual(
            PointTagParser.parse("Look here. [[POINT:5,6:Save]]"),
            ParsedReply(spoken: "Look here.", target: PointTarget(x: 5, y: 6, label: "Save", screen: nil))
        )
    }

    // MARK: - Malformed and hostile tags

    func testMalformedTagsAreRemovedAndNeverPoint() {
        let tags = [
            "[POINT]", "[POINT:]", "[POINT: ]", "[POINT:12]", "[POINT:12,]", "[POINT:,12:x]", "[POINT:1,2]",
            "[POINT:1,2:]", "[POINT:1,2: ]", "[POINT:a,b:Save]", "[POINT:-1,2:Save]", "[POINT:1,-2:Save]",
            "[POINT:nan,inf:Save]", "[POINT:1e9,2:Save]", "[POINT:0x10,2:Save]", "[POINT:1.,2:Save]",
            "[POINT:1,2,3:Save]", "[POINT:1;2:Save]", "[POINT 1,2 Save]", "[POINT x POINT:1,2:Save]", "[POINT:none:none]", "[POINTnone]",
            "[POINT:1,2:Save:screen0]", "[POINT:1,2:Save:screen99999999999999999999]", "[POINT:1,2::screen2]",
            "[POINT:\(String(repeating: "9", count: 400)),2:Save]", "[POINT:١,٢:Save]", "[point:??]",
        ]
        for tag in tags {
            XCTAssertEqual(PointTagParser.parse("Look here. \(tag)"), ParsedReply(spoken: "Look here.", target: nil), tag)
        }
    }

    func testTruncatedTagsAreRemovedAtEveryLength() {
        let tag = "[POINT:120,14:File: New [2]:screen2]"
        for length in 1..<tag.count {
            let cut = String(tag.prefix(length))
            XCTAssertEqual(PointTagParser.parse("Look here. \(cut)"), ParsedReply(spoken: "Look here.", target: nil), cut)
        }
    }

    func testTagInTheMiddleIsRemovedButDoesNotPoint() {
        XCTAssertEqual(
            PointTagParser.parse("The page says [POINT:1,2:Pay now] near the top."),
            ParsedReply(spoken: "The page says near the top.", target: nil)
        )
    }

    func testLastTagDecides() {
        let both = PointTagParser.parse("Look. [POINT:1,2:First] [POINT:3,4:Second]")
        XCTAssertEqual(both, ParsedReply(spoken: "Look.", target: PointTarget(x: 3, y: 4, label: "Second", screen: nil)))
        XCTAssertNil(PointTagParser.parse("Look. [POINT:1,2:First][POINT:none]").target)
        XCTAssertEqual(PointTagParser.parse("Look. [POINT:1,2:First] [POINT:3,"), ParsedReply(spoken: "Look.", target: nil))
    }

    func testUnclosedTagFollowedByAnotherTag() {
        let reply = PointTagParser.parse("Look. [POINT:1,2:Fir [POINT:3,4:Second]")
        XCTAssertEqual(reply, ParsedReply(spoken: "Look.", target: PointTarget(x: 3, y: 4, label: "Second", screen: nil)))
    }

    func testRemovingATagCannotAssembleANewOne() {
        let hostile = [
            "Look. [PO[POINT:none]INT:1,2:x]",
            "Look. [PO[POINT:none]INT:1,2:x[a]]",
            "Look. [[POINT:none]POINT:1,2:x[a]]",
            "Look. [[[POINT:none]POINT:none[a]]POINT:none[a]]",
            "Look. [[[[POINT:none]",
        ]
        for text in hostile {
            let spoken = PointTagParser.parse(text).spoken
            XCTAssertTrue(spoken.hasPrefix("Look."), text)
            XCTAssertFalse(spoken.uppercased().contains("[POINT"), "\(text) -> \(spoken)")
            XCTAssertFalse(spoken.hasSuffix("["), "\(text) -> \(spoken)")
        }
    }

    func testCombiningMarksOnBracketsDoNotHideATag() {
        let reply = PointTagParser.parse("Look here. [\u{301}POINT:1,2:x]\u{301}")
        XCTAssertFalse(reply.spoken.contains("POINT"))
        XCTAssertEqual(PointTagParser.parse("Look here. [POINT:none]\u{301}").spoken, "Look here.")
    }

    func testOrdinaryBracketsSurvive() {
        for text in ["Press [Enter] twice.", "Use items[0] here.", "The [pointer] moves.", "See [Points: 5] there."] {
            XCTAssertEqual(PointTagParser.parse(text), ParsedReply(spoken: text, target: nil))
        }
    }

    func testRemovedTagLeavesSingleSpaceAndKeepsLineBreaks() {
        XCTAssertEqual(PointTagParser.parse("One[POINT:none]two.\nThree.").spoken, "One two.\nThree.")
        XCTAssertEqual(PointTagParser.parse("One.\n[POINT:none]\nTwo.").spoken, "One.\n\nTwo.")
    }

    func testLargeHostileInputFinishesQuickly() {
        let started = Date()
        for unit in ["[POINT:1,2:x", "[", "[PO[POINT:none]INT:1,2:x[a]] ", "[ \t ", "]"] {
            let spoken = PointTagParser.parse(String(repeating: unit, count: 5_000)).spoken
            XCTAssertFalse(spoken.contains("[POINT"), unit)
        }
        let spaces = String(repeating: " ", count: 60_000)
        XCTAssertEqual(PointTagParser.parse("Hi. [POINT:1,2:\(spaces)x\(spaces)]").target?.label, "x")
        XCTAssertLessThan(Date().timeIntervalSince(started), 10)
    }

    // MARK: - Prompt

    func testEveryExampleTagInThePromptIsUnderstood() {
        let examples = WispPrompt.system.split(separator: "\n").filter { $0.contains("Reply: ") }
        XCTAssertGreaterThanOrEqual(examples.count, 3)
        for example in examples {
            let reply = PointTagParser.parse(String(example))
            XCTAssertFalse(reply.spoken.contains("["), String(example))
            XCTAssertEqual(reply.target == nil, example.hasSuffix("[POINT:none]"), String(example))
        }
        XCTAssertTrue(examples.contains { PointTagParser.parse(String($0)).target?.screen == 2 })
    }
}
