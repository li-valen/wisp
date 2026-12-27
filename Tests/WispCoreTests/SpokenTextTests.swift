import WispCore
import XCTest

final class SpokenTextTests: XCTestCase {
    private func check(_ pairs: KeyValuePairs<String, String>, line: UInt = #line) {
        for (written, spoken) in pairs { XCTAssertEqual(SpokenText.reading(of: written), spoken, line: line) }
    }

    func testPlainSentencesAreLeftAlone() {
        for text in [
            "Select the cells you want, then choose Chart in the toolbar.", "It costs $12.50, or about 15% less.",
            "The meeting is at 10:30 on March 3rd, 2027.", "I got 5! Great, isn't it?", "Call 617-555-0123.",
            "The user's self-test, a well-known T-shirt on the x-axis.", "Dr. Smith vs. Mr. Jones, e.g. today.",
            "192.168.1.1 is the router.", "Send it to jane.doe@example.com.", "Save it in ~/Developer/wisp/README.md now.",
            "GitHub, YouTube and iPhone.", "The 1990s were loud.", "",
        ] { check([text: text]) }
    }

    func testKeysAndMenus() {
        check([
            "Press Cmd+Shift+4, then Esc.": "Press Command Shift 4, then Escape.",
            "Use Ctrl+C, or ⌘C on a Mac.": "Use Control C, or Command C on a Mac.",
            "Click File > Export > PDF.": "Click File, Export, PDF.",
            "Click the + button, then the - button.": "Click the plus button, then the minus button.",
        ])
    }

    func testCode() {
        check([
            "Open AppState.swift and find viewDidLoad().": "Open App State dot swift and find view Did Load.",
            "Set user_id to 42 in config.json.": "Set user ID to 42 in config dot JSON.",
            "Run git rebase -i now.": "Run git rebase dash i now.",
            "Use `len(items)` in main.py.": "Use len of items in main dot pie.",
            "Node.js, C++ and C# on .NET.": "Node J S, C plus plus and C sharp on dot net.",
            "Python 3.12 and Node v20.11.1.": "Python 3 point 12 and Node 20 point 11 point 1.",
            "A == B && C != D": "A equals B and C is not equal to D",
        ])
    }

    func testNumbersAndShortForms() {
        check([
            "The file is 3.5 GB and took 2.5 hrs.": "The file is 3.5 gigabytes and took 2.5 hours.",
            "At 30 MB/s, 250ms or 60 fps.": "At 30 megabytes per second, 250 milliseconds or 60 frames per second.",
            "It took 1 min.": "It took 1 minute.",
            "Chapter IV, pages 12-15, No. 5.": "Chapter 4, pages 12 to 15, number 5.",
            "10k users and 2.5B people.": "10 thousand users and 2.5 billion people.",
            "A 16:9 screen at 1920x1080.": "a 16 to 9 screen at 1920 by 1080.",
        ])
    }

    func testMath() {
        check([
            "x^2 + 3x - 4 = 0": "x squared plus 3x minus 4 equals 0",
            "f(g(x)) = 2^n": "f of g of x equals 2 to the n",
            "E = mc^2": "E equals m c squared",
            "f'(x) = cos(x)": "f prime of x equals cosine of x",
            "P(A|B) = P(B|A) P(A) / P(B)": "P of A given B equals P of B given A times P of A over P of B",
            "x = (-b ± √(b² - 4ac)) / 2a": "x equals (minus b plus or minus the square root of b squared minus 4 A c), all over 2 A",
            "√2 ≈ 1.414": "the square root of 2 is about 1.414",
            "If a ≤ b, then b > 0.": "If A is at most b, then b is greater than 0.",
            "O(n log n) beats O(n^2).": "O of n log n beats O of n squared.",
            "n! grows, but it dropped to -5.": "n factorial grows, but it dropped to minus 5.",
            "α = 0.05 and 10^-3": "alpha equals 0.05 and 10 to the minus 3",
            "dy/dx = 3x²": "d y d x equals 3x squared",
            "x₁ and a_n": "x sub 1 and A sub n",
        ])
    }

    /// The odd spellings are words in `SpokenNames`.
    func testSmallWordsFollowTheWordBehindThem() {
        check([
            "Open the app, the user menu and the URL.": "Open thee app, the user menu and the URL.",
            "Go to Apple menu, then to Settings.": "Go tuh Apple menu, then to Settings.",
            "You're close to the end, so close it.": "You're cloce to thee end, so close it.",
            "Record your screen and check the record.": "Rekord your screen and check the record.",
        ])
        for word in ["thee", "tuh", "cloce", "rekord", "liv"] { XCTAssertNotNil(SpokenNames.pronunciations[word], word) }
    }

    func testMarkdownIsNotSpoken() {
        check(["Here's **bold**, `code` and *slanted* text.": "Here's bold, code and slanted text."])
    }

    func testOddInputDoesNotBreakIt() {
        for text in ["((((((", "^^^", "|", "f(((x)", "👩‍👩‍👧 ok", "\u{0}", String(repeating: "a(b", count: 400), "…", "-", "= ="] {
            _ = SpokenText.reading(of: text)
        }
    }
}
