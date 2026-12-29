import os
import XCTest
@testable import WispEars

final class SecondReaderTests: XCTestCase {
    private final class Reader: SpeechReading {
        let text: String, certainty: Double?
        private let count = OSAllocatedUnfairLock(initialState: 0)
        var readings: Int { count.withLock { $0 } }
        init(_ text: String, _ certainty: Double?) { (self.text, self.certainty) = (text, certainty) }
        func read(_ sound: [Float], in language: String?, expecting words: [String]) async throws -> ReadSpeech {
            count.withLock { $0 += 1 }
            return ReadSpeech(text: text, pieces: certainty.map { [.init(text: text, start: 0, end: 1, confidence: $0)] } ?? [])
        }
    }

    private func read(_ first: Reader, _ second: Reader, in language: String? = "en") async throws -> String {
        try await SecondReader(first, and: second).read([0], in: language, expecting: []).text
    }

    func testWhoeverIsSurerIsBelieved() async throws {
        let slip = try await read(Reader("Ja, eu beat is ja on", 0.55), Reader("Yeah, you beat it", 0.9))
        XCTAssertEqual(slip, "Yeah, you beat it")
        let other = try await read(Reader("Open Figma", 0.9), Reader("Open big mom", 0.7))
        XCTAssertEqual(other, "Open Figma")
    }

    func testNobodyIsAskedTwiceIfTheFirstOneIsSure() async throws {
        let second = Reader("Something else", 1)
        let text = try await read(Reader("Open the settings", 0.99), second)
        XCTAssertEqual(text, "Open the settings")
        XCTAssertEqual(second.readings, 0)
    }

    func testInAnotherLanguageOnlyTheFirstOneReads() async throws {
        let second = Reader("Vegas spat", 1)
        let text = try await read(Reader("Wie spät ist es", 0.6), second, in: "de")
        XCTAssertEqual(text, "Wie spät ist es")
        XCTAssertEqual(second.readings, 0)
    }

    /// Silence has no certainty. Whatever the second one makes of it does not count.
    func testNothingStaysNothing() async throws {
        let second = Reader("Yeah.", 0.4)
        let text = try await read(Reader("", nil), second)
        XCTAssertEqual(text, "")
        XCTAssertEqual(second.readings, 0)
    }
}
