import Foundation
import WispCore
import XCTest

/// Wisp's own voice in the sound of the microphone. All sound is made up: a buzz that is cut into syllables, which is as hard as a voice. Real voices are in
/// `EarsBench over`.
final class OwnVoiceFilterTests: XCTestCase {
    private static let rate = 16_000, piece = 1_600
    private let start = ContinuousClock.now

    /// - Parameter pitch: So that two of them are different voices.
    private func voice(_ seconds: Double, pitch: Double, loudness: Float, syllable: Double = 0.21) -> [Float] {
        var seed = UInt64(pitch)
        return (0 ..< Int(seconds * Double(Self.rate))).map { index in
            let time = Double(index) / Double(Self.rate)
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            let breath = Double(Int64(bitPattern: seed) >> 40) / Double(1 << 23)
            let tones = (1 ... 14).reduce(0.0) { $0 + sin(2 * .pi * pitch * Double($1) * time + Double($1 * $1)) / Double($1).squareRoot() }
            return Float((tones / 3 + breath * 0.3) * max(0, sin(.pi * time / syllable))) * loudness
        }
    }

    private func noise(_ count: Int) -> [Float] { voice(Double(count) / Double(Self.rate), pitch: 3, loudness: 0.0005, syllable: 1e9).map { $0 + 0.0003 } }

    /// Some of it straight, some from the walls, 30 ms late.
    private func echo(of speech: [Float], loudness: Float) -> [Float] {
        speech.indices.map { index in
            [(480, Float(1)), (560, 0.5), (900, -0.4), (1_700, 0.2)].reduce(Float(0)) { $0 + (index >= $1.0 ? speech[index - $1.0] * $1.1 : 0) } * loudness
        }
    }

    private struct Outcome { var noticedAt: [Double] = [], left: [Float] = [] }

    private func run(_ filter: OwnVoiceFilter, _ played: PlayedSound, speech: [Float], heard: [Float], jitter: Double = 0) -> Outcome {
        var outcome = Outcome()
        for index in 0 ..< speech.count / Self.piece {
            let range = index * Self.piece ..< (index + 1) * Self.piece, time = { (sample: Int) in self.start + .seconds(Double(sample) / Double(Self.rate)) }
            Array(speech[range]).withUnsafeBufferPointer { played.play($0, at: time(range.lowerBound) + .seconds(jitter * [0, 1, 0.3, 0.8, 0.1][index % 5])) }
            let clean = filter.hear(Array(heard[range]), until: time(range.upperBound))
            outcome.left += clean.samples
            if clean.begunBefore != nil { outcome.noticedAt.append(Double(range.upperBound) / Double(Self.rate)) }
        }
        return outcome
    }

    private func decibels(_ sound: some Collection<Float>) -> Double { 10 * log10(Double(sound.reduce(0) { $0 + $1 * $1 }) / Double(max(sound.count, 1)) + 1e-12) }

    func testItsOwnVoiceIsTakenOutAndNeverNoticed() {
        let speech = voice(8, pitch: 140, loudness: 0.1), heard = zip(echo(of: speech, loudness: 1), noise(speech.count)).map(+)
        let played = PlayedSound(sampleRate: Double(Self.rate)), outcome = run(OwnVoiceFilter(played), played, speech: speech, heard: heard)
        XCTAssertEqual(outcome.noticedAt, [])
        XCTAssertLessThan(decibels(outcome.left.suffix(32_000)), decibels(heard.suffix(32_000)) - 12)
    }

    /// Some devices do not say when a sound is heard, and then it is only known within some milliseconds.
    func testClocksThatAreNotExactDoNotMatter() {
        let speech = voice(8, pitch: 140, loudness: 0.1), heard = zip(echo(of: speech, loudness: 1), noise(speech.count)).map(+)
        let played = PlayedSound(sampleRate: Double(Self.rate)), outcome = run(OwnVoiceFilter(played), played, speech: speech, heard: heard, jitter: 0.008)
        XCTAssertEqual(outcome.noticedAt, [])
        XCTAssertLessThan(decibels(outcome.left.suffix(32_000)), decibels(heard.suffix(32_000)) - 7)
    }

    func testSomebodyWhoIsAsLoudIsNoticedInAMoment() throws {
        let speech = voice(8, pitch: 140, loudness: 0.1), person = [Float](repeating: 0, count: 5 * Self.rate) + voice(3, pitch: 97, loudness: 0.15, syllable: 0.4)
        let heard = zip(zip(echo(of: speech, loudness: 1), noise(speech.count)).map(+), person).map(+)
        let played = PlayedSound(sampleRate: Double(Self.rate)), outcome = run(OwnVoiceFilter(played), played, speech: speech, heard: heard)
        let first = try XCTUnwrap(outcome.noticedAt.first)
        XCTAssertGreaterThan(first, 5)
        XCTAssertLessThan(first, 5.6)
    }

    /// Nothing is played, so nothing may be changed.
    func testWithoutItsVoiceTheSoundStaysAsItIs() {
        let person = voice(2, pitch: 97, loudness: 0.1), played = PlayedSound(sampleRate: 24_000)
        let outcome = run(OwnVoiceFilter(played), PlayedSound(sampleRate: 24_000), speech: [Float](repeating: 0, count: person.count), heard: person)
        XCTAssertEqual(outcome.left, Array(person.prefix(outcome.left.count)))
        XCTAssertGreaterThan(outcome.left.count, person.count - 256)
    }

    // MARK: - Who talks over it

    private func hearing(_ pieces: [(left: Double, played: Double, count: Int)], in over: OverTalk = OverTalk()) -> OverTalk {
        pieces.reduce(over) { over, some in (0 ..< some.count).reduce(over) { over, _ in over.hearing(left: some.left, played: some.played) } }
    }

    func testAKeyOrADoorIsTooShort() {
        let calm = hearing([(-58, -22, 200)])
        XCTAssertNil(hearing([(-20, -22, 8), (-58, -22, 30)], in: calm).begunAgo)
        XCTAssertNotNil(hearing([(-20, -22, 16)], in: calm).begunAgo)
    }

    /// Until it knows how loud it is itself, nobody can be told from it.
    func testInTheFirstMomentNobodyIsNoticed() { XCTAssertNil(hearing([(-20, -22, 30)]).begunAgo) }

    func testAfterAMistakeItTakesMore() {
        let calm = hearing([(-45, -22, 200)]), louder = [(left: -30.0, played: -22.0, count: 20)]
        XCTAssertNotNil(hearing(louder, in: calm).begunAgo)
        XCTAssertNil(hearing(louder, in: hearing(louder, in: calm).mistaken).begunAgo)
        XCTAssertNotNil(hearing([(-10, -22, 20)], in: hearing(louder, in: calm).mistaken).begunAgo)
    }

    // MARK: - Its own words

    func testItsOwnWordsInFrontOfTheirsAreLeftOut() {
        let own = "It is up here in the corner, right beside the other buttons."
        XCTAssertEqual(OwnWords.without("beside the other buttons no I meant the red one", ofIts: own), "no I meant the red one")
        for words in ["the other one please", "it is wrong", "stop", "beside the other buttons"] { XCTAssertNotEqual(OwnWords.without(words, ofIts: own), "", words) }
        XCTAssertEqual(OwnWords.without("it is wrong", ofIts: own), "it is wrong")
    }

    func testOnlyItsOwnWordsInTheirOrderAreItsOwn() {
        let own = "It is up here in the corner, right beside the other buttons."
        for words in ["beside the other buttons", "The corner. Right", "here"] { XCTAssertTrue(OwnWords.isPart(words, of: own), words) }
        for words in ["the other corner", "stop", "", "beside the other buttons is what", own + " no"] { XCTAssertFalse(OwnWords.isPart(words, of: own), words) }
    }
}
