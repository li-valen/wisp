import XCTest
@testable import WispCore

/// Only the person's own words can put anything on the clipboard, so every sentence here counts.
final class LaTeXWordsTests: XCTestCase {
    private func check(_ sentences: [String], _ wish: LaTeXWish?, file: StaticString = #filePath, line: UInt = #line) {
        for sentence in sentences { XCTAssertEqual(LaTeXWords.wish(in: sentence), wish, sentence, file: file, line: line) }
    }

    func testCopyingTheBoard() {
        check([
            "Copy that as LaTeX", "copy the LaTeX", "Copy this board as LaTeX.", "copy that as latex, please", "Can you copy that as LaTeX?",
            "Hey Wisp, copy it as LaTeX to my clipboard", "Copy the diagram as LaTeX", "copy the whole derivation in LaTeX", "Copy LaTeX",
            "Put that on my clipboard as LaTeX", "Give me the LaTeX for the board", "Turn this board into LaTeX", "Copy what you just drew as LaTeX",
            "Give me the LaTeX", "I'd like the LaTeX of your diagram", "OK, now copy these equations as LaTeX", "LaTeX please", "Copy everything as LaTeX",
        ], .board)
    }

    func testReadingFromTheScreen() {
        check([
            "Give me the LaTeX for this", "LaTeX of this formula", "Turn this into LaTeX", "What's the LaTeX for this?", "Copy this formula as LaTeX",
            "Write that equation in LaTeX", "Can I get the LaTeX code for the second equation on this page?", "Convert this matrix to LaTeX",
            "Copy the LaTeX of the formula I'm pointing at", "Copy the second line as LaTeX", "Transcribe this into LaTeX please",
            "How do I write this in LaTeX?", "This formula in LaTeX", "Copy that from the slide as LaTeX", "I need the LaTeX for the diagram on the screen",
            "LaTeX this", "Make this LaTeX", "Do this in LaTeX", "Turn my handwriting into LaTeX", "The LaTeX for the second equation here",
        ], .screen)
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
        ], nil)
    }

    func testHowTheRecognizerWritesLaTeX() {
        check(["Copy that as lay tech", "copy that as La Tech", "copy that as la tex", "copy that as Lay-Tek", "copy that as latech"], .board)
        check(["Give me the lay tech for this", "turn this into law tech"], .screen)
        check(["What was the score of Louisiana Tech?", "I need this tech"], nil)
    }

    /// A long request asks for more than a copy, and Claude has to see all of it as it is.
    func testALongRequestIsAnOrdinaryQuestion() {
        check(["Give me the LaTeX for this " + Array(repeating: "and also something else", count: 8).joined(separator: " ")], nil)
    }
}
