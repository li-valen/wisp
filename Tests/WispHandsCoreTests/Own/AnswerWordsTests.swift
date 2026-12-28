import XCTest
@testable import WispHandsCore

final class AnswerWordsTests: XCTestCase {
    func testWhatIsDoneWithTheLastAnswer() {
        for (sentence, use) in [
            ("Copy your answer", .copy), ("copy your last answer please", .copy), ("Copy what you just said", .copy), ("can you copy what you said", .copy),
            ("Type your answer here", .insert(.answer)), ("insert your answer", .insert(.answer)), ("paste your last answer here, please", .insert(.answer)), ("write your answer here", .insert(.answer)), ("type what you just said", .insert(.answer)),
            ("Type it here", .insert(.text)), ("put it here", .insert(.text)), ("insert that", .insert(.text)), ("type the reply here", .insert(.text)), ("put that in there", .insert(.text)), ("Insert the draft", .insert(.text)), ("type it", .insert(.text)),
            ("type the command", .insert(.code)), ("paste that command here", .insert(.code)),
        ] as [(String, AnswerUse)] {
            XCTAssertEqual(AnswerWords.use(in: sentence), use, sentence)
        }
    }

    /// "Copy that" belongs to a board, to LaTeX or to Claude. "Write your answers" is the switch for the voice.
    func testEverythingElseIsForSomebodyElse() {
        for sentence in [
            "Copy that", "copy the answer", "copy it", "copy your answers into Notes", "write your answers", "write your answer", "paste it", "paste", "write it", "write it again", "put it in the bin", "insert a table", "insert it into the table",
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
}
