import XCTest
@testable import WispHandsCore

final class AnswerWordsTests: XCTestCase {
    func testWhatIsDoneWithTheLastAnswer() {
        for (sentence, use) in [
            ("Copy your answer", .copy), ("copy your last answer please", .copy), ("Copy the last answer", .copy), ("copy the last response", .copy), ("copy the answer", .copy), ("copy that answer please", .copy), ("Copy what you just said", .copy), ("can you copy what you said", .copy),
            ("Type your answer here", .insert(.answer)), ("insert your answer", .insert(.answer)), ("paste your last answer here, please", .insert(.answer)), ("write your answer here", .insert(.answer)), ("insert the last answer", .insert(.answer)), ("type the last answer here", .insert(.answer)), ("insert the answer", .insert(.answer)), ("paste that answer here", .insert(.answer)), ("type what you just said", .insert(.answer)),
            ("Type it here", .insert(.text)), ("put it here", .insert(.text)), ("insert that", .insert(.text)), ("type the reply here", .insert(.text)), ("put that in there", .insert(.text)), ("Insert the draft", .insert(.text)), ("type it", .insert(.text)), ("type it where the cursor is", .insert(.text)), ("Put that where my cursor is.", .insert(.text)),
            ("type the command", .insert(.code)), ("paste that command here", .insert(.code)),
        ] as [(String, AnswerUse)] {
            XCTAssertEqual(AnswerWords.use(in: sentence), use, sentence)
        }
    }

    /// "Copy that" belongs to a board, to LaTeX or to Claude. "Write your answers" is the switch for the voice.
    func testEverythingElseIsForSomebodyElse() {
        for sentence in [
            "Copy that", "copy it", "copy the answer to question two", "type the answer", "write the answer here", "put the answer here", "copy the last paragraph", "copy your answers into Notes", "write your answers", "write your answer", "paste it", "paste", "write it", "write it again", "put it in the bin", "insert a table", "insert it into the table",
            "type the answer to question two", "run the command", "what is your answer", "type your name", "put it away", "copy what you see",
        ] {
            XCTAssertNil(AnswerWords.use(in: sentence), sentence)
        }
    }

    func testEveryBeginningIsNoticed() {
        for sentence in ["Copy your last answer please", "type your answer here", "copy what you just said", "put that in there for me", "Can you paste that command here"] {
            XCTAssertNotNil(AnswerWords.use(in: sentence), sentence)
            let words = sentence.split(separator: " ")
            for count in 0 ... words.count {
                let soFar = words.prefix(count).joined(separator: " ")
                XCTAssertTrue(AnswerWords.mayBecomeUse(soFar), "“\(soFar)” of “\(sentence)”")
            }
        }
        for sentence in ["Copy the second paragraph", "type a reply", "Put the title in bold", "insert a table"] { XCTAssertFalse(AnswerWords.mayBecomeUse(sentence), sentence) }
    }

    // MARK: - How it gets to the cursor

    private let notes = FrontApp(name: "Notes", bundleID: "com.apple.Notes"), terminal = FrontApp(name: "Terminal", bundleID: "com.apple.Terminal")

    func testOneLineIsTypedAndSeveralArePasted() {
        XCTAssertEqual(CursorWay(for: "Friday works.", at: .text(isOneLine: false), in: notes), .types("Friday works."))
        XCTAssertEqual(CursorWay(for: "\n Friday works. \n", at: .unknown, in: notes), .types("Friday works."))
        let letter = "Dear Anna,\n\nFriday works.\n"
        XCTAssertEqual(CursorWay(for: letter, at: .text(isOneLine: false), in: notes), .pastes("Dear Anna,\n\nFriday works."))
        XCTAssertEqual(CursorWay(for: letter, at: .unknown, in: notes), .pastes("Dear Anna,\n\nFriday works."), "An app that says nothing gets it all the same")
        XCTAssertEqual(CursorWay(for: letter, at: .text(isOneLine: true), in: notes), .types("Dear Anna, Friday works."), "A field of one line has no room for more")
        XCTAssertEqual(CursorWay(for: "a\tb", at: .text(isOneLine: false), in: notes), .pastes("a\tb"), "Tab would lead away from the field")
    }

    /// Each line would run there as soon as it is in.
    func testSeveralLinesAreNotPastedIntoATerminal() {
        XCTAssertEqual(CursorWay(for: "cd wisp\nswift test", at: .text(isOneLine: false), in: terminal), .copies("cd wisp\nswift test"))
        XCTAssertEqual(CursorWay(for: "swift test", at: .text(isOneLine: false), in: terminal), .types("swift test"))
        XCTAssertEqual(CursorWay(for: "Run the tests:\n\nswift test", code: "swift test", at: .unknown, in: terminal), .types("swift test"), "The words around it are no command")
        XCTAssertEqual(CursorWay(for: "Run the tests:\n\nswift test", code: "swift test", at: .unknown, in: notes), .pastes("Run the tests:\n\nswift test"))
    }

    func testNothingIsDoneWhereNoTextGoes() {
        XCTAssertEqual(CursorWay(for: "Friday\nworks", at: .elsewhere, in: notes), .nowhere)
        XCTAssertEqual(CursorWay(for: "Friday works", at: .password, in: notes), .password)
    }
}
