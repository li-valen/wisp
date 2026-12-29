import XCTest
@testable import WispEars

/// Which words are told while somebody talks, and when they seem to be all.
final class LiveTextTests: XCTestCase {
    /// Readings that are 0.2 seconds apart.
    private func texts(_ readings: [String]) -> [LiveText] {
        readings.enumerated().reduce(into: [LiveText]()) { texts, reading in
            texts.append((texts.last ?? LiveText()).reading(reading.element, after: 0.2 * Double(reading.offset + 1)))
        }
    }

    /// Texts from a real recording.
    func testOnlyWhatTwoReadingsAgreeOnIsTold() {
        let told = texts(["No", "Is there a", "Is there a fact?", "Is there a faster", "Is there a faster way?", "Is there a faster way to"]).map(\.told)
        XCTAssertEqual(told, ["", "", "Is there a", "Is there a", "Is there a faster", "Is there a faster way"])
    }

    func testMarksAndCapitalsAreNoOtherWords() {
        XCTAssertEqual(texts(["wisp", "Wisp.", "Wisp, what"]).map(\.told), ["", "Wisp.", "Wisp,"])
    }

    func testTheSameWordsForAWhileAreSettled() {
        let settled = texts(["What does", "What does it do?", "What does it do.", "What does it do?", "What does it do and"]).map(\.isSettled)
        XCTAssertEqual(settled, [false, false, false, true, false])
    }

    /// A slow Mac reads less often. Then the time counts, and not the number of readings.
    func testItIsTheSoundThatCounts() {
        let once = LiveText().reading("Stop.", after: 0.6)
        XCTAssertFalse(once.reading("Stop.", after: 0.8).isSettled)
        XCTAssertTrue(once.reading("Stop.", after: 1.1).isSettled)
    }

    func testSilenceIsNeverSettled() {
        XCTAssertEqual(texts(["", "", "", "", ""]).filter(\.isSettled).count, 0)
    }

    func testWordsThatAreTakenBackAreGone() {
        XCTAssertEqual(texts(["Open the door", "Open the door", "Open a", "Open a"]).map(\.told), ["", "Open the door", "Open", "Open a"])
    }

    /// Nothing but the sign tells them apart.
    func testSignsCount() { XCTAssertEqual(texts(["5 $", "5 €"]).last?.told, "5") }
}
