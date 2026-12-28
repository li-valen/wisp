import WispCore
import XCTest
@testable import Wisp

/// The voice gets the first words of an answer before the rest of their sentence. What of that stands on one slip.
@MainActor
final class CaptionPartsTests: CaptionsTestCase {
    private static let start = "Dana Whitlock wrote it,", end = "according to the byline under the headline."

    func testTheBeginningOfASentenceStandsWithItsRest() throws {
        give(Self.start, Self.end)
        try voice(at: Self.start)
        XCTAssertEqual(shown, Self.start + " " + Self.end)
        try voice(at: Self.end)
        try voice(at: Self.end, past: "according to the ")
        XCTAssertEqual(seen.count, 1, "It stands for both")
    }

    /// It is over after half a second.
    func testAWordStandsWithWhatFollows() throws {
        give("Yes.", "Sure.", "It is open until nine.", "On Sundays only until six.")
        try voice(at: "Yes.")
        XCTAssertEqual(shown, "Yes. Sure. It is open until nine.")
        try voice(at: "It is open until nine.")
        try voice(at: "On Sundays only until six.")
        XCTAssertEqual(seen, ["Yes. Sure. It is open until nine.", "On Sundays only until six."], "Whole sentences stand alone")
    }

    /// Nothing changes shape while somebody reads it.
    func testWhatStandsThereNeverGrows() async throws {
        give(Self.start)
        try voice(at: Self.start)
        give(Self.end)
        try voice(at: Self.start, past: "Dana ")
        XCTAssertEqual(shown, Self.start)
        try voice(at: Self.end)
        XCTAssertEqual(seen, [Self.start, Self.end])
        captions.giveWay()
        captions.look()
        try await pass(600)
        XCTAssertEqual(shown, Self.end)
    }

    func testItComesBackAsItStood() async throws {
        give(Self.start, Self.end)
        try voice(at: Self.start)
        captions.giveWay()
        try voice(at: Self.end)
        try await pass(600)
        XCTAssertEqual(shown, Self.start + " " + Self.end)
    }

    func testWhatDoesNotFitOnOneSlipStaysApart() throws {
        let long = SlipTextTests.long + "."
        give("First of all,", long)
        try voice(at: "First of all,")
        XCTAssertEqual(shown, "First of all,")
        try voice(at: long)
        XCTAssertEqual(shown, SlipText.captions(of: long, breath: BreathGroups.longest).first?.lines.joined(separator: " "))
    }

    /// The panel has the answer as a whole.
    func testBothPartsCanBeInThePanel() throws {
        inPanel = Self.start + " " + Self.end
        give(Self.start, Self.end)
        try voice(at: Self.start)
        XCTAssertNil(shown)
        inPanel = ""
        captions.look()
        XCTAssertEqual(shown, Self.start + " " + Self.end)
    }
}
