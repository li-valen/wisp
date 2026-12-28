import WispCore
import XCTest
@testable import Wisp

/// The words of the voice on a clock that only the test moves. What else there is to see is made up.
@MainActor
class CaptionsTestCase: XCTestCase {
    private(set) var clock = ManualClock()
    private(set) var paper = WrittenVoice()
    private(set) var captions: Captions!
    var said: [String] = []
    var isWanted = true, isShowing = false, next = Captions.NextLine.end, inPanel = ""
    /// Everything that stood there, in order, and "" for nothing.
    private(set) var seen: [String] = []
    private var watch: Any?
    var shown: String? { paper.slip?.text.lines.joined(separator: " ") }

    override func setUp() async throws {
        (clock, paper, said, seen) = (ManualClock(), WrittenVoice(), [], [])
        (isWanted, isShowing, next, inPanel) = (true, false, .end, "")
        paper.clock = clock
        captions = Captions(on: paper)
        captions.isWanted = { [unowned self] in isWanted }
        captions.isShowing = { [unowned self] in isShowing }
        captions.nextLine = { [unowned self] in next }
        captions.isInPanel = { [unowned self] in !inPanel.isEmpty && inPanel.hasWords(of: $0) }
        watch = paper.$slip.dropFirst().sink { [unowned self] in seen += [$0?.text.lines.joined(separator: " ") ?? ""] }
    }

    func give(_ sentences: String...) {
        said += sentences
        sentences.forEach(captions.add)
    }

    /// The voice is at this sentence, and so far into it.
    func voice(at sentence: String, past part: String = "") throws {
        let index = try XCTUnwrap(said.firstIndex(of: sentence))
        captions.hears(at: letters(before: index) + part.letterCount, breath: BreathGroups.longest)
    }

    func letters(before index: Int) -> Int { said[..<index].reduce(0) { $0 + $1.letterCount } }

    func pass(_ milliseconds: Int) async throws {
        try await until("somebody waits") { clock.sleeping > 0 }
        clock.advance(by: .milliseconds(milliseconds))
        for _ in 0 ..< 20 { await Task.yield() }
        try await Task.sleep(for: .milliseconds(5))
    }
}
