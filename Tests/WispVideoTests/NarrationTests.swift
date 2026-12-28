import AVFoundation
import WispVisuals
import XCTest
@testable import WispVideo

final class NarrationTests: XCTestCase {
    private let rate = 1000.0

    private func voice(silence: Double, sound: Double, after: Double) -> [Float] {
        [Float](repeating: 0, count: Int(silence * rate)) + (0 ..< Int(sound * rate)).map { $0 % 2 == 0 ? 0.4 : -0.4 } + [Float](repeating: 0, count: Int(after * rate))
    }

    func testTheVoiceGetsToEachSentenceAtItsStart() throws {
        let narration = Narration(sampleRate: rate, [
            try Narration.Sentence("Ten letters", samples: voice(silence: 0, sound: 1, after: 0.5), sampleRate: rate),
            try Narration.Sentence("and more.", samples: voice(silence: 0, sound: 1, after: 0), sampleRate: rate),
        ])
        XCTAssertEqual(narration.length, 2.5, accuracy: 1e-9)
        XCTAssertEqual(narration.place(at: 0), .start)
        XCTAssertEqual(narration.place(at: 0.5).letters, 5)
        // All ten letters are said, and the pause belongs to nobody.
        XCTAssertEqual(narration.place(at: 1.2).letters, 10)
        XCTAssertEqual(narration.place(at: 1.5).letters, 10)
        XCTAssertGreaterThan(narration.place(at: 2.2).letters, 10)
        XCTAssertEqual(narration.place(at: 2.5), .end)
        let places = stride(from: 0, to: 2.6, by: 0.01).map(narration.place)
        XCTAssertEqual(places, places.sorted())
    }

    func testSilenceBeforeTheFirstWordCountsForNothing() throws {
        let sentence = try Narration.Sentence("abcd", samples: voice(silence: 0.4, sound: 0.4, after: 0.2), sampleRate: rate)
        let narration = Narration(sampleRate: rate, [sentence])
        XCTAssertEqual(narration.place(at: 0.39).letters, 0)
        XCTAssertEqual(narration.place(at: 0.61).letters, 2)
        XCTAssertEqual(narration.place(at: 0.85).letters, 4)
    }

    func testBrokenSoundIsRefused() {
        XCTAssertThrowsError(try Narration.Sentence("a", samples: [0, .nan], sampleRate: 24_000))
        XCTAssertThrowsError(try Narration.Sentence("a", samples: [0], sampleRate: 0))
    }

    func testASourceReadsEverySentenceInTurn() async throws {
        let rate = rate
        let source = Narration.reading(["One.", "  ", "Two."], sampleRate: rate) { sentence in
            [Float](repeating: sentence == "One." ? 0.5 : 0.25, count: 100)
        }
        let narration = try await source()
        XCTAssertEqual(narration.samples.count, 200)
        XCTAssertEqual(narration.samples.first, 0.5)
        XCTAssertEqual(narration.samples.last, 0.25)
    }

    /// Into memory. Nothing can be heard.
    func testTheVoiceOfMacOSSpeaksIntoMemory() async throws {
        let narration = try await MacNarrator.reading(["This square turns.", "It looks the same."])()
        XCTAssertGreaterThan(narration.length, 1)
        XCTAssertLessThan(narration.length, 12)
        XCTAssertGreaterThan(narration.samples.map(abs).max() ?? 0, 0.02)
        let second = VoicePlace.start.after("This square turns.")
        let time = try XCTUnwrap(stride(from: 0, to: narration.length, by: 0.02).first { narration.place(at: $0) >= second })
        XCTAssertGreaterThan(time / narration.length, 0.25)
        XCTAssertLessThan(time / narration.length, 0.75)
    }
}
