import WispCore
import XCTest

/// Where an answer repeats what Wisp typed, and where it only looks like that.
final class TypedTextTests: XCTestCase {
    private func hidden(_ text: String, _ typed: String...) -> String { typed.reduce(TypedText()) { $0.adding($1) }.hidden(in: text) }

    // MARK: - What is found

    func testATextIsFoundLineByLine() {
        let list = "Shopping list\nOat milk\n\t- Six eggs\n"
        XCTAssertEqual(hidden("Oat milk and six eggs are on your Shopping list.", list), "[8 characters] and [8 characters] are on your [13 characters].")
        XCTAssertEqual(hidden("It says: Shopping list Oat milk", list), "It says: [13 characters] [8 characters]")
        XCTAssertEqual(hidden("I looked for Swift Concurrency.", "swift concurrency\n"), "I looked for [17 characters].")
        XCTAssertEqual(hidden("Name: Anna, code: 4711", "Anna\t4711\n"), "Name: [4 characters], code: [4 characters]")
    }

    func testOneSentenceOfAMailIsFound() {
        let mail = "Dear Anna, thank you for the offer. I quit. Best, Robin"
        XCTAssertEqual(hidden("The middle says: I quit.", mail), "The middle says: [7 characters]")
        XCTAssertEqual(hidden("It ends with “best, Robin”", mail), "It ends with “[11 characters]”")
        XCTAssertEqual(hidden("You are welcome. Thanks!", "Thanks. See you at five."), "You are welcome. Thanks!", "one word of a line is in every other answer")
    }

    /// The end of a line, quotation marks and spaces are often different in what is said.
    func testSmallDifferencesDoNotMatter() {
        XCTAssertEqual(hidden("It says: I’m  coming – see you", "I'm coming – see you!"), "It says: [21 characters]")
        XCTAssertEqual(hidden("The password is hunter2! now", "hunter2!"), "The password is [8 characters] now")
        XCTAssertEqual(hidden("The password is hunter2 now", "hunter2!"), "The password is [7 characters] now")
        XCTAssertEqual(hidden("GRÜSSE AUS KÖLN", "Grüsse aus Köln"), "[15 characters]")
    }

    /// Names on the screen are cut, and a long text is often quoted by its beginning.
    func testTheBeginningOfATextIsFound() {
        let mail = "Dear Anna, I have thought about it for a long time and I am going to leave"
        XCTAssertEqual(hidden("Dear Anna, I have thought about it for a long time and I am…", mail), "[59 characters]…")
        XCTAssertEqual(hidden("It begins with “Dear Anna, I have...” and goes on.", mail), "It begins with “[17 characters]...” and goes on.")
        XCTAssertEqual(hidden("Dear Anna, I have a question", mail), "Dear Anna, I have a question", "somebody else may write like that")
    }

    /// There are no spaces around a word there.
    func testChineseIsFoundInTheMiddleOfASentence() {
        XCTAssertEqual(hidden("我写了保存文件。", "保存文件"), "我写了[4 characters]。")
        XCTAssertEqual(hidden("서울에서 만나요", "서울에"), "[3 characters]서 만나요")
    }

    // MARK: - What stays as it is

    func testAShortWordIsOnlyFoundAsAWord() {
        XCTAssertEqual(hidden("I searched the category page for cat.", "cat"), "I searched the category page for [3 characters].")
        XCTAssertEqual(hidden("I put the word there.", "the"), "I put [3 characters] word there.")
        XCTAssertEqual(hidden("Yesterday you said yes.", "yes"), "Yesterday you said [3 characters].")
        XCTAssertEqual(hidden("The file is 20240.", "2024"), "The file is 20240.")
        XCTAssertEqual(hidden("I am at home.", "I", "am", "", "\n"), "I am at home.")
    }

    /// What was put in is Wisp's own, and not looked through again.
    func testNothingIsHiddenTwice() {
        XCTAssertEqual(hidden("I typed hello there", "hello there", "characters"), "I typed [11 characters]")
        XCTAssertEqual(hidden("It has characters.", "characters"), "It has [10 characters].")
        XCTAssertEqual(hidden("hello there my friend", "hello there", "there my friend"), "[21 characters]", "they overlap")
        XCTAssertEqual(TypedText().hidden(in: "Nothing was typed"), "Nothing was typed")
        XCTAssertEqual(hidden("", "hello"), "")
    }

    func testOnlyNamesAreLookedThroughInASentenceOfWisp() {
        let typed = TypedText().adding("done").adding("Send \"now\" or never")
        XCTAssertEqual(typed.hiddenInNames(of: "1. click \"Send 'now' or never\": done"), "1. click \"[19 characters]\": done")
        XCTAssertEqual(typed.hiddenInNames(of: "press Return: done"), "press Return: done")
    }

    /// A day of dictating, and the longest answer. This happens between an answer and the next question.
    func testALotOfTypedTextTakesNoTime() {
        let lines = (0 ..< 40).map { "Line number \($0) of a mail that goes on for a while, as mails do" }.joined(separator: "\n")
        let typed = (0 ..< 50).reduce(TypedText()) { $0.adding("Mail \($1)\n" + lines.replacingOccurrences(of: "Line", with: "Line \($1)")) }
        let answer = String(repeating: "A sentence of the usual length, as Claude writes it. ", count: 40) + "Line 7 number 3 of a mail…"
        var text = ""
        let times = (0 ..< 20).map { _ in ContinuousClock().measure { text = typed.hidden(in: answer) } }
        XCTAssertTrue(text.hasSuffix("it. [25 characters]…"), String(text.suffix(60)))
        print("diary: looking through \(answer.count) characters for 2050 lines \(times.min() ?? .zero)")
        XCTAssertLessThan(times.min() ?? .seconds(1), .milliseconds(40))
    }
}
