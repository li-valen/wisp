import os
import WispEars
import XCTest
@testable import Wisp

/// Reads the same words from everything, or fails.
final class FakeReader: SpeechReading {
    struct Broken: Error {}
    private struct State {
        var text = "Open the settings.", certainty: Double?, isBroken = false, lengths: [Int] = [], time = Duration.zero, forgotten = 0
    }
    private let state = OSAllocatedUnfairLock(initialState: State())

    func say(_ text: String, certainty: Double? = nil) { state.withLock { ($0.text, $0.certainty) = (text, certainty) } }
    func breakDown() { state.withLock { $0.isBroken = true } }
    /// How long each reading takes from now on.
    func take(_ time: Duration) { state.withLock { $0.time = time } }
    var lengths: [Int] { state.withLock { $0.lengths } }
    var forgotten: Int { state.withLock { $0.forgotten } }
    func forget() async { state.withLock { $0.forgotten += 1 } }

    func read(_ sound: [Float], in language: String?, expecting words: [String]) async throws -> ReadSpeech {
        let (text, certainty, isBroken, time) = state.withLock { state in
            state.lengths += [sound.count]
            return (state.text, state.certainty, state.isBroken, state.time)
        }
        try await Task.sleep(for: time)
        if isBroken { throw Broken() }
        return ReadSpeech(text: text, pieces: certainty.map { [.init(text: text, start: 0, end: 1, confidence: $0)] } ?? [])
    }
}

/// A model for hearing made of stand-ins, in a folder of its own.
@MainActor
final class EarRig {
    static let path = "Encoder.mlmodelc/weights/weight.bin"

    let folder = FileManager.default.temporaryDirectory.appending(path: "wisp-ear-model-\(UUID().uuidString)", directoryHint: .isDirectory)
    let reader = FakeReader()
    let source: FakeSource
    let model: EarModel
    let loads = OSAllocatedUnfairLock(initialState: 0)

    init(problem: String? = nil, idle: Duration? = nil, isBroken: Bool = false, content: String = "weights", delay: Duration = .zero, second: EarModel? = nil) {
        let file = { () -> VoiceFile in
            var file = VoiceFile.sample(Self.path, Data("weights".utf8))
            file.repository = EarFileList.european.repository
            return file
        }()
        let source = FakeSource([Self.path: Data(content.utf8)], delay: delay)
        self.source = source
        model = EarModel(parts: EarModelParts(
            store: VoiceStore(folder: folder, files: [file]), loadGuard: LoadGuard(folder: folder), modelFolder: folder,
            problem: { problem }, makeSource: { _ in source },
            load: { [reader, loads] _ in
                loads.withLock { $0 += 1 }
                if isBroken { throw FakeReader.Broken() }
                return reader
            }
        ), second: second, idle: idle)
    }

    static func ready(idle: Duration? = nil) async throws -> EarRig {
        let rig = EarRig(idle: idle)
        rig.model.want(true)
        rig.model.getReady()
        try await until("the model is ready") { rig.model.canHear }
        return rig
    }

    var loadCount: Int { loads.withLock { $0 } }
    func remove() { try? FileManager.default.removeItem(at: folder) }
}

@MainActor
final class EarModelTests: XCTestCase {
    func testNothingIsFetchedUnlessItIsWanted() async throws {
        let rig = EarRig()
        defer { rig.remove() }
        rig.model.getReady()
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(rig.source.fetched, [])
        XCTAssertEqual(rig.model.status, .off)
    }

    func testItIsFetchedAndLoadedByItself() async throws {
        let rig = try await EarRig.ready()
        defer { rig.remove() }
        XCTAssertEqual(rig.source.fetched, [EarRig.path])
        XCTAssertEqual(rig.loadCount, 1)
        XCTAssertTrue(rig.model.isLoaded)
        let read = try await rig.model.borrow().value.read([0], in: nil, expecting: [])
        XCTAssertEqual(read.text, "Open the settings.")
        XCTAssertEqual(rig.loadCount, 1)
    }

    func testAMacThatCannotRunItSaysWhy() {
        let rig = EarRig(problem: "Not on this Mac.")
        rig.model.want(true)
        rig.model.getReady()
        XCTAssertEqual(rig.model.status, .unsupported("Not on this Mac."))
        XCTAssertFalse(rig.model.canHear)
        XCTAssertEqual(rig.source.fetched, [])
    }

    func testWrongFilesAreNotUsedAndCanBeFetchedAgain() async throws {
        let rig = EarRig(content: "a trick")
        defer { rig.remove() }
        rig.model.want(true)
        rig.model.getReady()
        try await until("it failed") { if case .failed = rig.model.status { true } else { false } }
        XCTAssertEqual(rig.loadCount, 0)
        rig.source.put(Data("weights".utf8), at: EarRig.path)
        rig.model.tryAgain()
        try await until("the model is ready") { rig.model.canHear }
    }

    func testAModelThatDoesNotLoadIsCheckedAnew() async throws {
        let rig = EarRig(isBroken: true)
        defer { rig.remove() }
        rig.model.want(true)
        rig.model.getReady()
        try await until("it failed") { rig.model.status == .failed("The model for hearing could not be loaded.") }
        XCTAssertFalse(FileManager.default.fileExists(atPath: rig.folder.appending(path: "checked").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: rig.folder.appending(path: "loading").path))
    }

    /// Core ML can end the whole app while it loads. That must not happen each time Wisp opens.
    func testItIsLeftAloneAfterTwoCrashes() throws {
        let rig = EarRig()
        defer { rig.remove() }
        try FileManager.default.createDirectory(at: rig.folder, withIntermediateDirectories: true)
        try LoadGuard(folder: rig.folder).loadingStarts()
        try LoadGuard(folder: rig.folder).loadingStarts()
        rig.model.want(true)
        rig.model.getReady()
        XCTAssertEqual(rig.model.status, .failed("Wisp quit twice while it was loading the model for hearing."))
    }

    func testTurningItOffStopsTheDownloadAndLetsGo() async throws {
        let rig = EarRig(delay: .seconds(5))
        defer { rig.remove() }
        rig.model.want(true)
        rig.model.getReady()
        try await until("the download has begun") { !rig.source.fetched.isEmpty }
        rig.model.want(false)
        XCTAssertEqual(rig.model.status, .off)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(rig.model.status, .off)
        XCTAssertEqual(rig.loadCount, 0)
    }

    /// It was looking at its files at that moment.
    func testTurningItOffAtOnceLeavesNothingHalfDone() async throws {
        let rig = EarRig(delay: .seconds(5))
        defer { rig.remove() }
        for _ in 1...5 {
            rig.model.want(true)
            rig.model.getReady()
            await Task.yield()
            rig.model.want(false)
            try await Task.sleep(for: .milliseconds(20))
            XCTAssertEqual(rig.model.status, .off)
        }
    }

    func testItLetsGoAfterAWhileAndIsBackForTheNextHold() async throws {
        let rig = try await EarRig.ready(idle: .milliseconds(60))
        defer { rig.remove() }
        try await until("it let go") { !rig.model.isLoaded }
        XCTAssertTrue(rig.model.canHear)
        _ = try await rig.model.borrow().value
        XCTAssertEqual(rig.loadCount, 2)
        XCTAssertTrue(rig.model.isLoaded)
    }

    func testEveryHoldPutsOffLettingGo() async throws {
        let rig = try await EarRig.ready(idle: .milliseconds(150))
        defer { rig.remove() }
        for _ in 0..<4 {
            try await Task.sleep(for: .milliseconds(60))
            _ = rig.model.borrow()
        }
        XCTAssertTrue(rig.model.isLoaded)
        XCTAssertEqual(rig.loadCount, 1)
    }

    func testOneThatStopsWorkingIsLeftAlone() async throws {
        let rig = try await EarRig.ready()
        defer { rig.remove() }
        rig.model.gaveUp()
        XCTAssertFalse(rig.model.canHear)
        rig.model.tryAgain()
        try await until("the model is ready") { rig.model.canHear }
    }

    // MARK: - The second one

    func testTheSecondOneComesAfterTheFirstAndOnlyForEnglish() async throws {
        let second = EarRig(), first = EarRig(second: second.model)
        defer { [first, second].forEach { $0.remove() } }
        first.model.want(true)
        first.model.getReady()
        try await until("the first one is ready") { first.model.canHear }
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(second.source.fetched, [], "nobody has said that they speak English")
        first.model.listens(forEnglish: true)
        try await until("the second one is ready") { first.model.hasSecond }
        XCTAssertEqual(first.loadCount, 1)
        first.model.listens(forEnglish: false)
        XCTAssertFalse(first.model.hasSecond)
        XCTAssertEqual(second.model.status, .off)
        XCTAssertTrue(first.model.canHear)
    }

    func testBothReadAndTheFirstGoesOnAloneIfTheSecondFails() async throws {
        let second = EarRig(), first = EarRig(second: second.model)
        defer { [first, second].forEach { $0.remove() } }
        first.model.listens(forEnglish: true)
        first.model.want(true)
        first.model.getReady()
        try await until("both are ready") { first.model.hasSecond }
        first.reader.say("Ja, eu beat is", certainty: 0.6)
        second.reader.say("Yeah, you beat it", certainty: 0.9)
        let both = try await first.model.borrow().value
        let heard = try await both.read([0], in: "en", expecting: []).text
        XCTAssertEqual(heard, "Yeah, you beat it")
        second.reader.breakDown()
        let alone = try await both.read([0], in: "en", expecting: []).text
        XCTAssertEqual(alone, "Ja, eu beat is")
        XCTAssertTrue(first.model.canHear)
    }

    func testTurningHearingOffTurnsBothOff() async throws {
        let second = EarRig(), first = EarRig(second: second.model)
        defer { [first, second].forEach { $0.remove() } }
        first.model.listens(forEnglish: true)
        first.model.want(true)
        first.model.getReady()
        try await until("both are ready") { first.model.hasSecond }
        first.model.want(false)
        XCTAssertEqual([first.model.status, second.model.status], [.off, .off])
    }

    func testWhichLanguageIsEnglish() {
        XCTAssertTrue(SystemEars.isEnglish("en", preferred: ["de-DE"]))
        XCTAssertTrue(SystemEars.isEnglish(nil, preferred: ["en-US", "de-DE"]))
        XCTAssertFalse(SystemEars.isEnglish(nil, preferred: ["de-DE", "en-US"]))
        XCTAssertFalse(SystemEars.isEnglish("fr", preferred: ["en-US"]))
        XCTAssertFalse(SystemEars.isEnglish(nil, preferred: []))
    }
}
