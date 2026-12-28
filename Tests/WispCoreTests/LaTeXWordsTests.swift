import XCTest
@testable import WispCore

/// Only the person's own words can put anything on the clipboard, so every sentence here counts.
final class LaTeXWordsTests: XCTestCase {
    private func check(_ sentences: [String], _ place: LaTeXWish.Place?, file: StaticString = #filePath, line: UInt = #line) {
        for sentence in sentences { XCTAssertEqual(LaTeXWords.wish(in: sentence)?.place, place, sentence, file: file, line: line) }
    }

    private func wish(_ sentence: String) throws -> LaTeXWish { try XCTUnwrap(LaTeXWords.wish(in: sentence), sentence) }

    func testCopyingTheBoard() {
        check([
            "Copy that as LaTeX", "copy the LaTeX", "Copy this board as LaTeX.", "copy that as latex, please", "Can you copy that as LaTeX?",
            "Hey Wisp, copy it as LaTeX to my clipboard", "Copy the diagram as LaTeX", "copy the whole derivation in LaTeX", "Copy LaTeX",
            "Put that on my clipboard as LaTeX", "Give me the LaTeX for the board", "Turn this board into LaTeX", "Copy what you just drew as LaTeX",
            "Give me the LaTeX", "I'd like the LaTeX of your diagram", "OK, now copy these equations as LaTeX", "LaTeX please", "Copy everything as LaTeX",
            "I want to copy that as LaTeX", "Copy that as LaTeX for me right now", "Copy the whole thing as LaTeX", "Can you LaTeX the board",
            "Copy the proof you just gave me as LaTeX", "Turn the derivation into LaTeX",
        ], .board)
    }

    /// With "copy" the thing is there already, so its name is enough.
    func testCopyingWhatWispDrewByItsName() {
        check([
            "Copy the commutative diagram as LaTeX", "Copy the formula as LaTeX", "Copy the equation as LaTeX", "Copy the matrix as LaTeX",
            "Copy the exact sequence as LaTeX", "Copy the long exact sequence as LaTeX", "Copy the row reduction as LaTeX",
            "Copy your answer as LaTeX", "Copy the result as LaTeX", "Copy both boards as LaTeX", "Copy the expression as LaTeX",
            "Give me your answer in LaTeX", "Copy the proof of this as LaTeX",
        ], .board)
        check([
            "Copy the formula on the slide as LaTeX", "Copy the matrix in my notes as LaTeX", "Copy the first equation as LaTeX",
            "Copy the formula under the pointer as LaTeX", "Copy that matrix as LaTeX", "Copy the last line of the proof as LaTeX",
            "Copy my proof as LaTeX",
        ], .screen)
    }

    func testReadingFromTheScreen() {
        check([
            "Give me the LaTeX for this", "LaTeX of this formula", "Turn this into LaTeX", "What's the LaTeX for this?", "Copy this formula as LaTeX",
            "Write that equation in LaTeX", "Can I get the LaTeX code for the second equation on this page?", "Convert this matrix to LaTeX",
            "Copy the LaTeX of the formula I'm pointing at", "Copy the second line as LaTeX", "Transcribe this into LaTeX please",
            "How do I write this in LaTeX?", "This formula in LaTeX", "Copy that from the slide as LaTeX", "I need the LaTeX for the diagram on the screen",
            "LaTeX this", "Make this LaTeX", "Do this in LaTeX", "Turn my handwriting into LaTeX", "The LaTeX for the second equation here",
            "What is the LaTeX for this?", "Turn this to LaTeX", "Write this proof in LaTeX", "Give me the LaTeX for the proof on this page",
            "Turn this into LaTeX and copy it", "Give me the LaTeX for this and put it on my clipboard", "Give me the equation that I'm pointing at in LaTeX",
            "Give me the LaTeX for the equation in my homework",
        ], .screen)
    }

    func testLaTeXAsAVerb() {
        check([
            "LaTeX this", "Can you LaTeX this for me", "Please LaTeX this formula", "Could you please LaTeX that equation", "LaTeX the second equation",
            "LaTeX my handwriting for me, please", "LaTeX my proof", "Could you LaTeX this up for me",
        ], .screen)
    }

    /// What the copy is for changes nothing.
    func testAPurposeIsNoSecondRequest() {
        check([
            "Copy that as LaTeX so I can paste it into Overleaf", "Copy that as LaTeX for my document", "Copy that as LaTeX to paste into my problem set",
            "Copy that as LaTeX into Overleaf", "Copy the LaTeX for my homework", "Copy that as LaTeX so that I can use it in my paper",
        ], .board)
        check([
            "Give me the LaTeX for this so I can paste it into Overleaf", "Give me the correct LaTeX for this", "Give me the exact LaTeX of this formula",
            "Give me the LaTeX for this to use in my paper", "Turn this into LaTeX for my pset",
        ], .screen)
        // Here Wisp is asked to put it there.
        check([
            "Put this into Overleaf as LaTeX", "Copy that as LaTeX and paste it into Overleaf", "Paste this as LaTeX", "Write that in my document in LaTeX",
            "Correct this LaTeX", "Give me a LaTeX document",
        ], nil)
    }

    func testWithoutTheReasons() throws {
        XCTAssertEqual(try wish("Copy that as LaTeX without the reasons"), LaTeXWish(.board, isPointedAt: true, hasReasons: false))
        XCTAssertEqual(try wish("Copy the derivation without reasons as LaTeX"), LaTeXWish(.board, kinds: [.lines], hasReasons: false))
        XCTAssertTrue(try wish("Copy that as LaTeX with the reasons").hasReasons)
        check(["Copy that as LaTeX without the diagram"], nil)
    }

    /// Only what is there already can be copied. The rest is work for Claude, who must not be told to leave out the reasons.
    func testNewWorkIsAnOrdinaryQuestion() {
        check([
            "Do this problem in LaTeX", "Write the solution to this in LaTeX", "Write a solution to this in LaTeX", "Give me the proof of this in LaTeX",
            "Write the proof of this theorem in LaTeX", "Show me the steps for this in LaTeX", "Give me the answer to this in LaTeX",
            "Give me the inverse of this matrix in LaTeX", "Give me the LaTeX for the solution to this", "Solve this in LaTeX", "Prove this in LaTeX",
            "Simplify this in LaTeX", "Give me the transpose of this in LaTeX", "Give me the integral of this in LaTeX", "Do the proof in LaTeX",
            "Give me the derivation of that formula in LaTeX", "Do my homework in LaTeX", "Give me your solution to this in LaTeX",
            "Copy that as LaTeX and write the proof", "Give me the LaTeX for the proof of this", "Write the equation for this in LaTeX",
        ], nil)
    }

    func testAProofThatIsNotThereYetIsNewWork() throws {
        for sentence in ["Give me the proof in LaTeX", "Show me the steps in LaTeX", "Write the derivation in LaTeX", "Give me your solution in LaTeX"] {
            XCTAssertEqual(try wish(sentence).place, .board, sentence)
            XCTAssertTrue(try wish(sentence).mayBeNew, sentence)
        }
        for sentence in ["Copy the proof as LaTeX", "Turn the derivation into LaTeX", "Give me the LaTeX for the proof", "Give me the LaTeX", "Copy that as LaTeX"] {
            XCTAssertFalse(try wish(sentence).mayBeNew, sentence)
        }
    }

    func testWhichBoardIsMeant() throws {
        let cases: [(String, [LaTeXWish.Kind], isAll: Bool)] = [
            ("Copy that as LaTeX", [], false), ("Copy the board as LaTeX", [], false), ("Copy the derivation as LaTeX", [.lines], false),
            ("Copy the proof as LaTeX", [.lines], false), ("Copy the matrix as LaTeX", [.lines], false), ("Copy the diagram as LaTeX", [.diagram], false),
            ("Copy the commutative diagram as LaTeX", [.diagram], false), ("Copy the exact sequence as LaTeX", [.diagram, .lines], false),
            ("Copy both boards as LaTeX", [], true), ("Copy all the boards as LaTeX", [], true), ("Copy all of it as LaTeX", [], false),
            ("Copy the derivation and the diagram as LaTeX", [.lines, .diagram], true), ("Copy everything as LaTeX", [], true),
        ]
        for (sentence, kinds, isAll) in cases {
            XCTAssertEqual(try wish(sentence).kinds, kinds, sentence)
            XCTAssertEqual(try wish(sentence).isAll, isAll, sentence)
        }
    }

    func testWhatThePointerIsOn() throws {
        for sentence in ["Give me the LaTeX for this", "Turn this into LaTeX", "Give me that in LaTeX", "Copy this board as LaTeX", "Copy this formula as LaTeX"] {
            XCTAssertTrue(try wish(sentence).isPointedAt, sentence)
        }
        for sentence in ["Give me the LaTeX for this page", "Copy the derivation as LaTeX", "Copy the second line of this as LaTeX", "Give me the LaTeX"] {
            XCTAssertFalse(try wish(sentence).isPointedAt, sentence)
        }
        XCTAssertTrue(try wish("Copy this formula as LaTeX").isOneFormula)
        XCTAssertFalse(try wish("Give me the LaTeX for this").isOneFormula)
    }

    func testEverythingElse() {
        check([
            "", "Copy that", "Copy this to the clipboard", "What is LaTeX?", "Why is this LaTeX not compiling?", "What does this LaTeX mean?",
            "What's wrong with the LaTeX for this matrix?", "Don't copy that as LaTeX", "Is this written in LaTeX?", "Explain this in simple words",
            "How do I write a matrix in LaTeX?", "Give me a LaTeX template for this homework", "Which LaTeX package do I need for this?",
            "Prove that the kernel is a subspace and copy it as LaTeX", "Fix this LaTeX", "Give me tips for writing in LaTeX",
            "Is latex paint good for this wall?", "Never give me the LaTeX for this", "Open the LaTeX file", "Where is the export to LaTeX button?",
            "What's the LaTeX command for this symbol?", "Turn off LaTeX in this app",
            "Write a proof in LaTeX", "The LaTeX for this is broken", "What does the LaTeX for this do?", "Read this LaTeX to me", "Undo that LaTeX",
            "Copy that in LaTeX and open Overleaf", "Type this in LaTeX", "Make this LaTeX prettier", "Check this LaTeX",
            "Is this the correct LaTeX?", "Change this LaTeX", "Change the LaTeX", "Read the LaTeX to me", "Write this up in LaTeX", "I need the LaTeX to use this package",
        ], nil)
    }

    /// A copy that was asked for and not made must not go by in silence, or something old is pasted.
    func testACopyThatIsNotUnderstoodIsNoticed() {
        for sentence in [
            "Prove that the kernel is a subspace and copy it as LaTeX", "Copy that in LaTeX and open Overleaf", "Copy the blue thing as LaTeX",
            "Copy that as LaTeX without the diagram", "Put my name on the clipboard in LaTeX", "Solve this, then please copy it as LaTeX",
            "I want you to copy the blue thing as LaTeX", "Give me a copy of the blue thing in LaTeX",
            "Grab the blue thing as LaTeX", "Do this problem and copy it as LaTeX",
        ] { XCTAssertTrue(LaTeXWords.isUnclearCopy(sentence), sentence) }
        for sentence in [
            "Copy that as LaTeX", "Give me the LaTeX for this", "Don't copy that as LaTeX", "Why can't I copy this as LaTeX?", "What is LaTeX?",
            "Copy that", "How do I copy LaTeX from a PDF?", "Do this problem in LaTeX",
            // Somebody else copies here, or nobody does.
            "I get an error when I copy this LaTeX into Overleaf", "Tell me why Overleaf complains when I copy LaTeX from this PDF",
            "Explain the copy command in LaTeX", "Add a button to copy the LaTeX", "The LaTeX on my clipboard has an error",
            "I copy this LaTeX and get an error", "Do I have to copy the LaTeX of this by hand?",
        ] { XCTAssertFalse(LaTeXWords.isUnclearCopy(sentence), sentence) }
    }

    /// Claude draws the answer to these, and the LaTeX of it takes one more sentence.
    func testWorkThatIsWantedAsLaTeX() {
        for sentence in [
            "Do this problem in LaTeX", "Write the solution to this in LaTeX", "Give me the proof of this in LaTeX", "Give me the proof in LaTeX",
            "Solve this in LaTeX, please", "Prove that the kernel is a subspace in LaTeX", "Give me the LaTeX for the solution to this",
        ] { XCTAssertTrue(LaTeXWords.wantsNewWork(sentence), sentence) }
        for sentence in [
            "Solve this", "Copy that as LaTeX", "Give me the LaTeX for this", "How do I write a matrix in LaTeX?", "What is LaTeX?",
            "Why does this not compile in LaTeX?", "Don't write it in LaTeX", "Fix this LaTeX", "Open the LaTeX file",
        ] { XCTAssertFalse(LaTeXWords.wantsNewWork(sentence), sentence) }
    }

    func testHowTheRecognizerWritesLaTeX() {
        check(["Copy that as lay tech", "copy that as La Tech", "copy that as la tex", "copy that as Lay-Tek", "copy that as latech", "Copy that is LaTeX", "copy that has la tech"], .board)
        check(["Give me the lay tech for this", "turn this into law tech"], .screen)
        check(["What was the score of Louisiana Tech?", "I need this tech"], nil)
    }

    /// A long request asks for more than a copy, and Claude has to see all of it as it is.
    func testALongRequestIsAnOrdinaryQuestion() {
        check(["Give me the LaTeX for this " + Array(repeating: "and also something else", count: 8).joined(separator: " ")], nil)
    }

    /// A chapter of a thesis stands still nowhere, whichever words it has.
    func testAPastedChapterTakesNoTime() {
        let chapter = Array(repeating: "so we copy the proof of this lemma in LaTeX for my notes and then to the class", count: 1200).joined(separator: " ")
        let start = ContinuousClock.now
        XCTAssertNil(LaTeXWords.wish(in: chapter))
        XCTAssertFalse(LaTeXWords.isUnclearCopy(chapter))
        _ = LaTeXWords.wantsNewWork(chapter)
        XCTAssertLessThan(start.duration(to: .now), .seconds(3), "even here, where nothing is optimized")
    }
}
