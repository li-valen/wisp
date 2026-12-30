import AVFoundation
import os
import XCTest
@testable import WispEars

/// Reads one word from every 1000 samples that are not silent.
private final class CountingReader: SpeechReading {
    struct Broken: Error {}
    private struct State {
        var lengths: [Int] = [], languages: [String?] = [], words: [[String]] = []
        var isBroken = false, running = 0, most = 0, forgotten = 0, runningWhenForgotten = 0
    }
    private let state = OSAllocatedUnfairLock(initialState: State())
    private let time: Duration

    /// Of the first piece, and of another one.
    private let sure: [Double]

    init(time: Duration = .zero, sure: [Double] = []) { (self.time, self.sure) = (time, sure) }

    var lengths: [Int] { state.withLock { $0.lengths } }
    var most: Int { state.withLock { $0.most } }
    var languages: [String?] { state.withLock { $0.languages } }
    var words: [[String]] { state.withLock { $0.words } }
    var forgotten: Int { state.withLock { $0.forgotten } }
    var runningWhenForgotten: Int { state.withLock { $0.runningWhenForgotten } }
    func breakDown() { state.withLock { $0.isBroken = true } }
    func forget() async {
        state.withLock {
            $0.forgotten += 1
            $0.runningWhenForgotten += $0.running
        }
    }

    func read(_ sound: [Float], in language: String?, expecting words: [String]) async throws -> ReadSpeech {
        let isBroken = state.withLock { state in
            state.lengths += [sound.count]
            state.languages += [language]
            state.words += [words]
            state.running += 1
            state.most = max(state.most, state.running)
            return state.isBroken
        }
        defer { state.withLock { $0.running -= 1 } }
        try await Task.sleep(for: time)
        if isBroken { throw Broken() }
        return ReadSpeech(text: (0..<(sound.filter { $0 != 0 }.count / 1000)).map { "w\($0)" }.joined(separator: " "), pieces: sure.map { .init(text: "", start: 0, end: 0, confidence: $0) })
    }
}

@MainActor
final class LiveReaderTests: XCTestCase {
    private var news: [LiveReader.News] = []
    private var failures = 0
    private let quick = LiveReader.Pace(every: .milliseconds(20), share: 1)

    private func reader(_ source: CountingReader, expecting words: [String] = [], pace: LiveReader.Pace? = nil, loading: Duration = .zero) -> LiveReader {
        LiveReader(in: "en", expecting: words, pace: pace ?? quick) {
            try await Task.sleep(for: loading)
            return source
        } onNews: { [unowned self] in
            switch $0 {
            case .success(let one): news += [one]
            case .failure: failures += 1
            }
        }
    }

    private func wait(for what: String, _ condition: () -> Bool) async throws {
        for _ in 0..<400 where !condition() { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(condition(), what)
    }

    private let piece = [Float](repeating: 0.1, count: 1000)

    /// The room goes on after a word, and the next reading has the word as well.
    private func say(_ live: LiveReader) async throws {
        live.sound.append(piece)
        try await Task.sleep(for: .milliseconds(40))
        live.sound.append([0])
    }

    func testTheTextGrowsWithTheSoundAndTheLastOneIsFinal() async throws {
        let live = reader(CountingReader())
        try await say(live)
        try await wait(for: "the first word") { news.last?.text == "w0" }
        try await say(live)
        try await wait(for: "the second word") { news.last?.text == "w0 w1" }
        live.sound.append(piece)
        live.end()
        try await wait(for: "the final text") { news.last?.isFinal == true }
        XCTAssertEqual(news.last?.text, "w0 w1 w2")
        XCTAssertEqual(news.filter(\.isFinal).count, 1)
    }

    func testTheSameTextIsToldOnceAndOldSoundIsNotReadAgain() async throws {
        let source = CountingReader()
        let live = reader(source)
        try await say(live)
        try await wait(for: "the first word") { !news.isEmpty }
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertEqual(source.lengths, [1000, 1001])
        live.sound.append([0])
        try await wait(for: "another reading") { source.lengths.count == 3 }
        XCTAssertEqual(news, [.init(text: "w0", isFinal: false)])
        live.cancel()
    }

    func testItSaysHowSureTheModelIs() async throws {
        let live = reader(CountingReader(sure: [0.4, 0.8]))
        try await say(live)
        try await wait(for: "the first word") { !news.isEmpty }
        XCTAssertEqual(try XCTUnwrap(news.last?.certainty), 0.6, accuracy: 0.001)
        live.end()
        try await wait(for: "the final text") { news.last?.isFinal == true }
        XCTAssertEqual(try XCTUnwrap(news.last?.certainty), 0.6, accuracy: 0.001)
        XCTAssertNil(ReadSpeech(text: "", pieces: []).certainty)
    }

    /// The same text is told once more when it has stayed the same for long enough.
    func testWordsThatHaveSettledAreToldWhileTheKeysAreStillDown() async throws {
        let live = reader(CountingReader())
        try await say(live)
        try await wait(for: "the word") { news.last?.text == "w0" }
        XCTAssertEqual(news.last?.isSettled, false)
        live.sound.append([Float](repeating: 0, count: Int(LiveText.rest * Parakeet.sampleRate)))
        try await wait(for: "that it has settled") { news.last?.isSettled == true }
        XCTAssertEqual(news.last?.isFinal, false)
        XCTAssertEqual(news.count, 2)
        live.cancel()
    }

    /// The sound is dropped as soon as nobody needs it.
    func testNothingOfTheSoundIsLeft() async throws {
        let live = reader(CountingReader())
        live.sound.append(piece)
        live.end()
        try await wait(for: "the final text") { news.last?.isFinal == true }
        try await wait(for: "forgetting") { live.sound.count == 0 }
        live.sound.append(piece)
        XCTAssertEqual(live.sound.count, 0)

        let dropped = reader(CountingReader())
        dropped.sound.append(piece)
        dropped.cancel()
        XCTAssertEqual(dropped.sound.count, 0)
    }

    func testNothingIsToldAfterCancelling() async throws {
        let live = reader(CountingReader(time: .milliseconds(60)))
        live.sound.append(piece)
        try await Task.sleep(for: .milliseconds(30))
        live.cancel()
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertEqual(news, [])
        XCTAssertEqual(failures, 0)
    }

    func testOnlyOneReadsAtATimeAndSlowReadingLeavesRoom() async throws {
        let source = CountingReader(time: .milliseconds(50))
        let live = reader(source, pace: .init(every: .milliseconds(10), share: 0.5))
        for _ in 0..<30 {
            live.sound.append(piece)
            try await Task.sleep(for: .milliseconds(10))
        }
        live.end()
        try await wait(for: "the final text") { news.last?.isFinal == true }
        XCTAssertEqual(source.most, 1)
        XCTAssertLessThanOrEqual(source.lengths.count, 6)
        XCTAssertEqual(news.last?.text.split(separator: " ").count, 30)
    }

    /// The model may have to be loaded first. What is said meanwhile is not lost.
    func testWhatIsSaidWhileTheModelLoadsIsHeard() async throws {
        let live = reader(CountingReader(), loading: .milliseconds(80))
        live.sound.append(piece)
        live.sound.append(piece)
        live.end()
        try await wait(for: "the final text") { news.last?.isFinal == true }
        XCTAssertEqual(news.last?.text, "w0 w1")
    }

    func testTroubleIsToldOnceAtTheEnd() async throws {
        let source = CountingReader()
        source.breakDown()
        let live = reader(source)
        live.sound.append(piece)
        try await Task.sleep(for: .milliseconds(60))
        XCTAssertEqual(failures, 0)
        live.end()
        try await wait(for: "the trouble") { failures == 1 }
        XCTAssertEqual(news, [])
    }

    /// The words make the model hear things in silence, so it is asked without them first.
    func testExpectedWordsOnlyCountOnceSomethingWasHeard() async throws {
        let source = CountingReader()
        let live = reader(source, expecting: ["Wisp"])
        live.sound.append([Float](repeating: 0, count: 500))
        try await wait(for: "a reading of silence") { source.words.count == 1 }
        try await say(live)
        try await wait(for: "the word") { news.last?.text == "w0" }
        live.end()
        try await wait(for: "the final text") { news.last?.isFinal == true }
        XCTAssertEqual(Array(source.words.prefix(3)), [[], [], ["Wisp"]])
        XCTAssertTrue(source.words.dropFirst(2).allSatisfy { $0 == ["Wisp"] }, "one reading is enough from then on")
        XCTAssertEqual(source.languages.last, "en")
    }

    func testInSilenceTheWordsAreNeverUsed() async throws {
        let source = CountingReader()
        let live = reader(source, expecting: ["Wisp"])
        live.sound.append([Float](repeating: 0, count: 4000))
        live.end()
        try await wait(for: "the final text") { news.last?.isFinal == true }
        XCTAssertEqual(news.last?.text, "")
        XCTAssertTrue(source.words.allSatisfy(\.isEmpty))
    }

    /// Whatever ends the hold, the model forgets it once, and after its last reading.
    func testTheModelForgetsEachHoldOnce() async throws {
        let source = CountingReader(time: .milliseconds(40))
        let ended = reader(source)
        ended.sound.append(piece)
        ended.end()
        try await wait(for: "the final text") { news.last?.isFinal == true }
        ended.cancel()
        try await Task.sleep(for: .milliseconds(60))
        XCTAssertEqual(source.forgotten, 1)
        let dropped = reader(source)
        dropped.sound.append(piece)
        try await Task.sleep(for: .milliseconds(20))
        dropped.cancel()
        try await wait(for: "forgetting") { source.forgotten == 2 }
        XCTAssertEqual(source.runningWhenForgotten, 0)
    }

    func testABufferIsTakenAsItIs() throws {
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: Parakeet.sampleRate, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4))
        buffer.frameLength = 3
        for index in 0..<3 { buffer.floatChannelData?[0][index] = Float(index) }
        let sound = SoundSoFar()
        sound.append(buffer)
        XCTAssertEqual(sound.samples, [0, 1, 2])
    }

    /// Two questions were not heard at all while a build used all of the Mac: a word needs two readings, and after each it rested for as long as that had taken.
    func testOnABusyMacItRestsForAMomentOnly() async throws {
        let live = reader(CountingReader(time: .seconds(1)), pace: .standard), start = ContinuousClock.now
        live.sound.append([Float](repeating: 0.1, count: 3_000))
        while news.isEmpty, start.duration(to: .now) < .seconds(5) {
            live.sound.append([0])
            try await Task.sleep(for: .milliseconds(20))
        }
        while news.last?.text != "w0 w1 w2", start.duration(to: .now) < .seconds(5) { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertLessThan(start.duration(to: .now), .milliseconds(2_800))
        live.cancel()
    }
}
