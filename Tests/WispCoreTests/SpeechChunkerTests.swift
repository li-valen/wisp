import XCTest
@testable import WispCore

final class SpeechChunkerTests: XCTestCase {
    /// Feeds the pieces in order and returns what was emitted while streaming and at the end.
    private func run(_ pieces: [String]) -> (streamed: [String], finished: [String]) {
        let start: (SpeechChunker, [String]) = (SpeechChunker(), [])
        let end = pieces.reduce(start) { state, piece in
            let (next, sentences) = state.0.appending(piece)
            return (next, state.1 + sentences)
        }
        return (end.1, end.0.finish())
    }

    private func all(_ text: String) -> [String] {
        let result = run([text])
        return result.streamed + result.finished
    }

    /// Splits by unicode scalar, so pieces can even cut a character in half.
    private func pieces(of text: String, size: Int) -> [String] {
        let scalars = Array(text.unicodeScalars)
        return stride(from: 0, to: scalars.count, by: size).map { start in
            String(String.UnicodeScalarView(scalars[start..<min(start + size, scalars.count)]))
        }
    }

    // MARK: - Sentences

    func testEmitsASentenceAsSoonAsTheNextOneStarts() {
        let (first, none) = SpeechChunker().appending("Open the File menu.")
        XCTAssertEqual(none, [])
        let (second, sentences) = first.appending(" Then pick")
        XCTAssertEqual(sentences, ["Open the File menu."])
        XCTAssertEqual(second.finish(), ["Then pick"])
    }

    func testAppendingLeavesTheOriginalUnchanged() {
        let (original, _) = SpeechChunker().appending("One. Tw")
        _ = original.appending("o. Three. ")
        XCTAssertEqual(original.finish(), ["Tw"])
    }

    func testSplitsOnQuestionExclamationEllipsisAndLineBreaks() {
        XCTAssertEqual(
            all("Ready? Go! Hmm... okay… now\nNew line\r\nLast"),
            ["Ready?", "Go!", "Hmm...", "okay…", "now", "New line", "Last"]
        )
    }

    func testKeepsClosingQuotesAndParenthesesWithTheirSentence() {
        XCTAssertEqual(
            all("It says \"Stop.\" Then (I think.) **Done.** Bye."),
            ["It says \"Stop.\"", "Then (I think.)", "**Done.**", "Bye."]
        )
    }

    func testSplitsFullWidthPunctuationWithoutSpaces() {
        XCTAssertEqual(
            all("開いて。「保存。」次へ\u{FF01}終わり\u{FF1F}はい"),
            ["開いて。", "「保存。」", "次へ\u{FF01}", "終わり\u{FF1F}", "はい"]
        )
    }

    func testDecimalsVersionsAndFileNamesStayWhole() {
        let text = "Set it to 3.5 or 0.25 in main.swift on macOS 14.2 at apple.com today."
        XCTAssertEqual(all(text), [text])
        XCTAssertEqual(all("Use version 14.2. Then restart."), ["Use version 14.2.", "Then restart."])
    }

    func testDecimalSplitAcrossPiecesStaysWhole() {
        XCTAssertEqual(run(["It costs 3", ".", "5", "0 dollars", ". ", "Fine"]).streamed, ["It costs 3.50 dollars."])
    }

    func testAbbreviationsDoNotEndASentence() {
        let texts = [
            "Ask Dr. Lee or Mrs. Diaz about it.", "Use a browser, e.g. Safari, i.e. the default.",
            "Compare tabs vs. spaces today.", "Meet at 5 p.m. in the U.S. office.", "Written by J. R. Smith himself.",
            "Pick a color (e.g. red) first.", "Fonts, icons, etc. live here.",
        ]
        for text in texts {
            XCTAssertEqual(all("Yes. " + text + " Next one."), ["Yes.", text, "Next one."], text)
        }
    }

    func testWordsThatOnlyLookLikeAbbreviationsStillEndASentence() {
        XCTAssertEqual(all("No. That is the last. It is a test. Done."), ["No.", "That is the last.", "It is a test.", "Done."])
    }

    func testNumberedListMarkerStaysWithItsItem() {
        XCTAssertEqual(all("1. Open Settings.\n2. Choose Sound."), ["1. Open Settings.", "2. Choose Sound."])
        XCTAssertEqual(all("There are 3. Pick one."), ["There are 3.", "Pick one."])
    }

    func testNothingSpeakableEmitsNothing() {
        XCTAssertEqual(all(""), [])
        XCTAssertEqual(all(" \n\n . \n --- \n"), [])
    }

    // MARK: - The first piece

    func testTheFirstPieceEndsAtACommaWithEnoughWordsBeforeIt() {
        let result = run(["Select the cells you", " want,", " then choose Chart, near the middle", ". It is blue, too. "])
        XCTAssertEqual(
            result.streamed, ["Select the cells you want,", "then choose Chart, near the middle.", "It is blue, too."]
        )
    }

    func testTheFirstPieceIsReadyAsSoonAsTheGapAfterTheCommaIsHere() {
        let (waiting, nothing) = SpeechChunker().appending("Select the cells you want,")
        XCTAssertEqual(nothing, [], "It could still become a number such as 1,964")
        XCTAssertEqual(waiting.appending(" ").1, ["Select the cells you want,"])
    }

    func testAShortStartWaitsForTheNextCommaOrTheWholeSentence() {
        XCTAssertEqual(all("First, open the menu. Then wait, please."), ["First, open the menu.", "Then wait, please."])
        XCTAssertEqual(all("Yes, you can: press Save. Done."), ["Yes, you can: press Save.", "Done."])
        XCTAssertEqual(all("Yes, you can do that: press Save."), ["Yes, you can do that:", "press Save."])
    }

    func testOnlyTheFirstPieceMayBeShorterThanASentence() {
        XCTAssertEqual(all("Sure. Select the cells you want, then press Save."), ["Sure.", "Select the cells you want, then press Save."])
    }

    func testNumbersAndTimesDoNotEndTheFirstPiece() {
        for text in ["The total of that is 1,964 dollars.", "The meeting tomorrow starts at 9:45 sharp."] {
            XCTAssertEqual(all(text), [text])
        }
    }

    func testTheFirstPieceKeepsAClosingQuote() {
        XCTAssertEqual(all("Look for the item \"Save As,\" then click it."), ["Look for the item \"Save As,\"", "then click it."])
    }

    func testTheFirstPieceInScriptsWithoutSpaces() {
        XCTAssertEqual(all("表のセルを選んでから、グラフを押して。はい、次。"), ["表のセルを選んでから、", "グラフを押して。", "はい、次。"])
        XCTAssertEqual(all("はい、押して。"), ["はい、押して。"])
    }

    func testAFirstPieceBeforeATagNeverSpeaksTheTag() {
        XCTAssertEqual(run(["Click on the red button, ", "[POINT:1,2:a, b]"]).streamed, ["Click on the red button,"])
        XCTAssertEqual(all("Click on the red button,[POINT:1,2:a, b]"), ["Click on the red button,"])
        XCTAssertEqual(all("[POINT:1,2:one two three four five, six] Done"), ["Done"])
    }

    // MARK: - Tags

    func testSentenceBeforeATagIsEmittedWhileTheTagStreams() {
        XCTAssertEqual(run(["Click Save.", " [PO"]).streamed, ["Click Save."])
        XCTAssertEqual(run(["Click Save.", "["]).streamed, ["Click Save."])
    }

    func testTagIsNeverSpokenAtAnyCut() {
        let text = "Click Save. It is on the left. [POINT:10,20:Time: 3. 5! Now:screen2]"
        let scalars = Array(text.unicodeScalars)
        for cut in 0...scalars.count {
            let head = String(String.UnicodeScalarView(scalars[..<cut]))
            let tail = String(String.UnicodeScalarView(scalars[cut...]))
            let whole = run([head, tail])
            XCTAssertEqual(whole.streamed + whole.finished, ["Click Save.", "It is on the left."], "cut \(cut)")

            let stopped = run([head])
            let spoken = (stopped.streamed + stopped.finished).joined(separator: " ")
            XCTAssertFalse(spoken.contains("["), "stopped at \(cut): \(spoken)")
            XCTAssertFalse(spoken.contains("POINT"), "stopped at \(cut): \(spoken)")
        }
    }

    func testOrdinaryBracketsAreHeldThenSpokenAtTheEnd() {
        let result = run(["Now press [En", "ter]. Then ", "wait. Done. [POINT:none]"])
        XCTAssertEqual(result.streamed, [])
        XCTAssertEqual(result.finished, ["Now press [Enter].", "Then wait.", "Done."])
    }

    func testTextAfterATagIsStillSpoken() {
        XCTAssertEqual(all("One. [POINT:1,2:a. b] Two. Three."), ["One.", "Two.", "Three."])
    }

    func testPunctuationAfterATagIsNotSpokenAlone() {
        XCTAssertEqual(all("Click Save. [POINT:1,2:Save]."), ["Click Save."])
    }

    // MARK: - Any split gives the same result

    private let samples = [
        "Dr. Lee said \"go.\" Set it to 3.5. 1. Open it.\r\n2. Close it… okay? Yes! [POINT:1,2:a: b. c:screen2]",
        "開いて。「保存。」次へ\u{FF01}Cafe\u{301}. Done.) Bye 👩‍👩‍👧. [Enter] works. So does this. [POINT:none]",
        "表のセルを選んでください、」グラフを、押して。[POINT:none]",
        "One.[POINT:3,4:x[1]] Two. [POINT:5,",
        "Hidden [PO[POINT:none]INT:1,2:x[a]] tag. End.",
        "Select the cells you want, 1. Open 2,5 of them; then \"go,\" please: done. Yes, that is all, friend. [POINT:1,2:a, b]",
        "It is up there on the left,[POINT:1,2:x] next to it, as before.",
    ]

    func testPieceSizeNeverChangesTheResult() {
        for sample in samples {
            let expected = all(sample)
            for size in 1...sample.unicodeScalars.count {
                let result = run(pieces(of: sample, size: size))
                XCTAssertEqual(result.streamed + result.finished, expected, "size \(size): \(sample)")
            }
        }
    }

    func testSpokenWordsMatchTheParsedReply() {
        func words(_ text: String) -> [Substring] { text.split { $0.isWhitespace } }
        for sample in samples.dropFirst(3) + ["Click Save. Then wait 2.5 seconds. [POINT:1,2:Save]"] {
            XCTAssertEqual(words(all(sample).joined(separator: " ")), words(PointTagParser.parse(sample).spoken), sample)
        }
    }

    func testLongStreamStaysFast() {
        let started = Date()
        let result = run(Array(repeating: "word ", count: 500) + ["[POINT:none]"])
        XCTAssertEqual(result.finished.count, 1)
        XCTAssertLessThan(Date().timeIntervalSince(started), 10)
    }
}
