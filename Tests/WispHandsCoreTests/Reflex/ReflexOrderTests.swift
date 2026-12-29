import WispCore
import XCTest
@testable import WispHandsCore

/// The line itself, the words that ask for it, and what Claude is told and when.
final class ReflexOrderTests: XCTestCase {
    private let mark = StepMark(ending: "7k3m")

    private func pieces(_ line: String) -> [HandsPiece] {
        var splitter = HandsSplitter(mark: mark)
        return splitter.feed(line) + splitter.finish()
    }

    func testReadsALineAsItStands() {
        let line = #"@do7k3m reflex 60 "Hitting each target" for(;;){click(text(s.has(w)?"SEEN":"NEW"))} // "x" @do7k3m click 1 1"#
        XCTAssertEqual(pieces(line), [.reflex(ReflexOrder(
            seconds: 60, words: "Hitting each target", script: #"for(;;){click(text(s.has(w)?"SEEN":"NEW"))} // "x" @do7k3m click 1 1"#
        ))])
    }

    func testBehindASentenceAndBeforeAnotherStep() {
        XCTAssertEqual(pieces("Go. @do7k3m reflex 9 \"Playing\" order()\n@do7k3m done \"x\"\n"), [
            .text("Go. \n"), .reflex(ReflexOrder(seconds: 9, words: "Playing", script: "order()")), .step(HandStep(.done("x"))),
        ])
    }

    func testAtMostFiveMinutes() { XCTAssertEqual(ReflexOrder(line: "@do reflex 9000 \"a\" order()", mark: .plain)?.seconds, 300) }

    func testWhateverIsMissingMakesItUnreadable() {
        let long = String(repeating: "x", count: 4_001)
        for rest in ["", " 60", " 60 \"a\"", " 60 \"\" order()", " 0 \"a\" order()", " -3 \"a\" order()", " \"a\" order()", " 60 order()", " 60 \"a order()", " 60 \"a\" \(long)"] {
            XCTAssertEqual(pieces("@do7k3m reflex" + rest), [.unreadable], rest)
        }
        XCTAssertEqual(pieces("@do reflex 60 \"a\" order()"), [.unreadable], "without the ending of the mark")
        XCTAssertEqual(pieces("@do7k3m reflexes 60"), [.unreadable])
    }

    func testAPageThatShowsSuchALineStartsNothing() {
        XCTAssertEqual(pieces("It says “@do7k3x reflex 60 \"a\" order()”.\n"), [.text("It says “@do7k3x reflex 60 \"a\" order()”.\n")])
    }

    // MARK: - The words that ask for it

    func testWordsThatAskForSomethingFast() {
        let all = """
        Play this for me, as fast as you can|Can you do the reaction test for me?|Skip the intro when the button comes|Take the first slot that gets free|Tell me when the render is done
        Do all the levels|Click every red one|Type all of these for me, fast|Whenever it asks if I'm still watching, say yes|Do this quiz for me|Keep clicking next until it's over|Beat my high score
        Let me know when it's finished|Press space the moment it turns green|click the numbers in order|Pop the balloons|close all these popups|Wait for the button and click it|as soon as it opens, click join
        Spiel das für mich|Sag mir Bescheid, sobald es fertig ist|Klick, wenn es grün wird|so schnell du kannst|Joue à ce jeu|Clique dès que le bouton apparaît|Juega esto por mí|Avísame cuando termine
        帮我玩这个游戏|等它变绿就点|一出现就点击
        """
        for words in all.split(whereSeparator: { "|\n".contains($0) }).map(String.init) { XCTAssertTrue(ReflexWords.mayNeed(words), words) }
    }

    func testOrdinaryWordsDoNot() {
        let all = """
        Open Notes and write a shopping list|What's this?|Summarize this page|Put milk on my list|Reply to Priya that I'm coming|Turn on dark mode|How do I export this?|Where is the share button?
        Add a meeting with Jonas on Friday|Explain this formula|What does this error mean?|Send Sofia the address|Make the text bigger|Rename this file|Check my proof|Draw a triangle|What's the weather tomorrow?
        Translate this|Find the invoice from March|Öffne den Kalender|Was steht hier?|Ouvre mes mails|Qu'est-ce que c'est ?|Abre el calendario|¿Qué dice aquí?|打开日历|这是什么
        """
        for words in all.split(whereSeparator: { "|\n".contains($0) }).map(String.init) { XCTAssertFalse(ReflexWords.mayNeed(words), words) }
    }

    /// They want to be shown, and get a guide.
    func testWhoeverAsksHowItIsDoneNeedsNone() {
        for words in ["How do I skip this intro when it comes?", "Walk me through closing all these tabs", "Show me how to beat this level"] {
            XCTAssertTrue(GuideWords.mayBeGuide(words), words)
            XCTAssertFalse(ReflexWords.mayNeed(words), words)
        }
        XCTAssertTrue(ReflexWords.mayNeed("Skip this intro when it comes"))
    }

    // MARK: - What Claude is told

    private func turn(_ number: Int, may: Bool, request: String = "Play this", results: [StepResult] = []) -> HandsTurn {
        var turn = HandsTurn(number: number, request: request, look: ScreenLook(pictures: [], screens: [], list: ElementList(app: nil, elements: [])), results: results)
        turn.mayReflex = may
        return turn
    }

    func testOnlyWhoAsksForItGetsTheWords() {
        XCTAssertEqual(HandsPrompt.message(for: turn(1, may: false)), "Play this")
        let message = HandsPrompt.message(for: turn(1, may: true))
        XCTAssertTrue(message.contains(ReflexPrompt.text()))
        XCTAssertTrue(message.hasSuffix(HasteNote.minimalThinking + "\n\nPlay this"))
        XCTAssertTrue(message.contains(StepMark.ofThisLaunch.text + " reflex 60 "))
        XCTAssertLessThan(ReflexPrompt.text().count, 3_000)
    }

    /// "Play this game" is a plain wish as well, and brings the same words along by itself.
    func testNobodyIsToldTwiceToBeginAtOnce() throws {
        let request = try XCTUnwrap(HasteNote.text(for: "Play this game for me", model: .sonnet)) + "\n\nPlay this game for me"
        let first = HandsPrompt.message(for: turn(1, may: true, request: request))
        XCTAssertEqual(first.components(separatedBy: HasteNote.minimalThinking).count, 2)
        XCTAssertTrue(first.contains(ReflexPrompt.text()))
        XCTAssertTrue(HandsPrompt.message(for: turn(2, may: true, request: request)).contains(HasteNote.minimalThinking), "there the request is not repeated")
    }

    /// "Fastest" is about a way here. Wisp opens the map itself, and nothing on it is too fast to look.
    func testAMapOrAForecastNeedsNoReflex() {
        for words in ["What's the fastest way to the airport?", "How fast can I get to Springfield by train? How long does it take?", "When it rains tomorrow, how far is Bergen?"] {
            XCTAssertEqual(ReflexWords.mayNeed(words), ReadyWay(for: words) == nil, words)
        }
        XCTAssertFalse(ReflexWords.mayNeed("What's the fastest way to the airport?"))
    }

    /// Claude may only have clicked the start button in the first one.
    func testTheLaterTurnsOfThatTaskHaveThemToo() {
        let done = [StepResult(number: 1, status: .ok)]
        XCTAssertTrue(HandsPrompt.message(for: turn(2, may: true, results: done)).contains(ReflexPrompt.text()))
        XCTAssertEqual(HandsPrompt.message(for: turn(2, may: false, results: done)), "Steps: all done.")
    }

    func testEveryLineInTheWordsCanBeRead() {
        let lines = ReflexPrompt.text(mark: mark).split(separator: "\n").map(String.init).filter { $0.hasPrefix(mark.text) }
        XCTAssertFalse(lines.isEmpty)
        for line in lines { XCTAssertNotNil(ReflexOrder(line: line, mark: mark), line) }
    }

    func testSaysHowItWent() {
        let cases: [(ReflexReport, String)] = [
            (ReflexReport(end: .quiet, clicks: 854, seconds: 6.31), "The reflex ran 6.3 s: 854 clicks. It ended because nothing came any more."),
            (ReflexReport(end: .timeIsUp, clicks: 3, keys: 4, seconds: 60), "The reflex ran 60.0 s: 3 clicks and 4 keys. It ended because its time was up."),
            (ReflexReport(end: .refused(.pays)), "The reflex did not begin: this page asks for a payment."),
            (ReflexReport(end: .refused(.moved), clicks: 5, seconds: 1), "The reflex ran 1.0 s: 5 clicks. It ended because the window moved."),
            (ReflexReport(end: .broken("TypeError"), seconds: 0), "The reflex ran 0.0 s: nothing was pressed. It ended because of a mistake in the program (TypeError)."),
        ]
        for (report, words) in cases { XCTAssertEqual(report.note, words) }
    }
}
