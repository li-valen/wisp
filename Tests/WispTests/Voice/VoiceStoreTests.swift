import XCTest
@testable import Wisp

/// The files of the natural voice: what is fetched, from where, and that nothing wrong is kept.
final class VoiceStoreTests: XCTestCase {
    private var folder: URL!

    override func setUp() {
        folder = FileManager.default.temporaryDirectory.appending(path: "wisp-store-\(UUID().uuidString)", directoryHint: .isDirectory)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private let weights = Data("the same weights".utf8)
    private let model = Data("a model".utf8)
    private var files: [VoiceFile] {
        [
            .sample("ANE-v3/decoder/A.mlpackage/weight.bin", weights), .sample("ANE-v3/decoder/B.mlpackage/weight.bin", weights),
            .sample("ANE/KokoroAlbert.mlpackage/Manifest.json", model),
        ]
    }
    private var source: FakeSource {
        FakeSource([files[0].path: weights, files[1].path: weights, files[2].path: model])
    }

    private func exists(_ file: VoiceFile) -> Bool { FileManager.default.fileExists(atPath: folder.appending(path: file.place).path) }

    func testEverythingIsFetchedOnceAndEqualFilesOnlyOneTime() async throws {
        let (store, source) = (VoiceStore(folder: folder, files: files), source)
        let shares = Shares()
        try await store.complete(from: source) { shares.add($0) }
        XCTAssertEqual(source.fetched.count, 2)
        XCTAssertTrue(files.allSatisfy(exists))
        XCTAssertEqual(shares.last, 1)
        let isComplete = await store.isComplete
        XCTAssertTrue(isComplete)
        try await VoiceStore(folder: folder, files: files).complete(from: source) { _ in }
        XCTAssertEqual(source.fetched.count, 2)
        XCTAssertEqual(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
    }

    func testAFileWithOtherContentIsNotKept() async throws {
        let (store, source) = (VoiceStore(folder: folder, files: files), source)
        source.put(Data("a trick".utf8), at: files[2].path)
        do {
            try await store.complete(from: source) { _ in }
            XCTFail("It was accepted")
        } catch {
            XCTAssertEqual(error as? VoiceFileError, .wrongContent(files[2].path))
        }
        XCTAssertFalse(exists(files[2]))
        let isComplete = await store.isComplete
        XCTAssertFalse(isComplete)
    }

    func testAnInterruptedDownloadGoesOnWhereItWas() async throws {
        let store = VoiceStore(folder: folder, files: files)
        let partial = FakeSource([files[0].path: weights, files[1].path: weights])
        do { try await store.complete(from: partial) { _ in }; XCTFail("A file is missing") } catch {}
        let rest = source
        try await store.complete(from: rest) { _ in }
        XCTAssertTrue(files.allSatisfy(exists))
        XCTAssertTrue(rest.fetched.contains(files[2].path))
    }

    func testADamagedFileIsFetchedAgain() async throws {
        let store = VoiceStore(folder: folder, files: files)
        try await store.complete(from: source) { _ in }
        try Data("damage".utf8).write(to: folder.appending(path: files[2].place))
        try await store.distrust()
        let again = source
        try await store.complete(from: again) { _ in }
        XCTAssertEqual(again.fetched, [files[2].path])
        XCTAssertEqual(try Data(contentsOf: folder.appending(path: files[2].place)), model)
    }

    func testOtherFilesAreAskedForWhenTheListChanges() async throws {
        try await VoiceStore(folder: folder, files: Array(files[0...1])).complete(from: source) { _ in }
        let isComplete = await VoiceStore(folder: folder, files: files).isComplete
        XCTAssertFalse(isComplete)
    }

    func testPackagesGoOnceCoreMLHasItsOwnCopy() async throws {
        let store = VoiceStore(folder: folder, files: files)
        try await store.complete(from: source) { _ in }
        let compiled = folder.appending(path: files[0].place.replacing("A.mlpackage/weight.bin", with: "A.mlmodelc"))
        try FileManager.default.createDirectory(at: compiled, withIntermediateDirectories: true)
        try Data().write(to: compiled.appending(path: "coremldata.bin"))
        try await store.tidy()
        XCTAssertFalse(exists(files[0]))
        XCTAssertTrue(exists(files[1]), "It was not compiled yet")
        let isComplete = await store.isComplete
        XCTAssertTrue(isComplete)
    }

    /// An early version put some models in the wrong folder, and macOS 27 needs others than macOS 26.
    func testWhatOtherVersionsLeftBehindGoes() async throws {
        let store = VoiceStore(folder: folder, files: files)
        try await store.complete(from: source) { _ in }
        let model = VoiceFileList.modelFolder
        let left = ["\(model)/voices/KokoroVocoder.mlpackage/a.bin", "\(model)/fold/Fold_100.mlmodelc/a.bin",
                    "\(model)/decoder/Old.mlpackage/a.bin", "kokoro-82m-coreml/ANE-v3/an-older-release/en/a.bin"]
        let kept = ["\(model)/voices/af_heart.bin", "\(model)/base/KokoroAlbert.mlmodelc/coremldata.bin", "kokoro/us_lexicon_cache.json"]
        for place in left + kept {
            let url = folder.appending(path: place)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("x".utf8).write(to: url)
        }
        try await store.tidy()
        let isThere = { (place: String) in FileManager.default.fileExists(atPath: self.folder.appending(path: place).path) }
        XCTAssertEqual(left.filter(isThere), [])
        XCTAssertEqual(kept.filter(isThere), kept)
    }

    func testAVoiceNeedsAllItsRows() throws {
        let row = [Float](repeating: 0.25, count: VoiceRows.width)
        let rows = Dictionary(uniqueKeysWithValues: (1...VoiceRows.count).map { (String($0), row) })
        XCTAssertEqual(try VoiceRows.flattened(rows, name: "v").count, VoiceRows.count * VoiceRows.width)
        XCTAssertThrowsError(try VoiceRows.flattened(rows.filter { $0.key != "7" }, name: "v"))
        XCTAssertThrowsError(try VoiceRows.flattened(rows.merging(["7": [1]]) { $1 }, name: "v"))
    }

    // MARK: - The real list

    func testTheListOnlyNamesTheOfficialRepository() throws {
        XCTAssertEqual(VoiceFileList.files.count, 99)
        XCTAssertEqual(Set(VoiceFileList.files.map(\.place)).count, 99)
        for file in VoiceFileList.files {
            let address = try file.address.absoluteString
            XCTAssertTrue(address.hasPrefix("https://huggingface.co/FluidInference/kokoro-82m-coreml/resolve/"), address)
            XCTAssertEqual(file.revision.count, 40)
        }
    }

    func testEachRouteLeavesOutTheFilesOfTheOther() {
        let system = { OperatingSystemVersion(majorVersion: $0, minorVersion: 6, patchVersion: 0) }
        XCTAssertEqual(KokoroRoute.route(on: system(26)), .graphics)
        XCTAssertEqual(KokoroRoute.route(on: system(27)), .neuralEngine)
        XCTAssertEqual(VoiceFileList.files.filter(KokoroRoute.graphics.needs).count, 78)
        XCTAssertEqual(VoiceFileList.files.filter(KokoroRoute.neuralEngine.needs).count, 96)
    }

    func testPlacesWhereFluidAudioLooks() {
        func place(_ path: String) -> String { VoiceFile(size: 1, sha256: "", revision: "", path: path).place }
        let models = "kokoro-82m-coreml/ANE-v3/\(VoiceFileList.release)/en"
        XCTAssertEqual(place("ANE-v3/fast/native-source.json"), "\(models)/fast/native-source.json")
        XCTAssertEqual(place("ANE/vocab.json"), "\(models)/vocab.json")
        XCTAssertEqual(place("ANE/af_heart.bin"), "\(models)/voices/af_heart.bin")
        XCTAssertEqual(place("ANE/Tail.mlmodelc/weights/weight.bin"), "\(models)/base/Tail.mlmodelc/weights/weight.bin")
        XCTAssertEqual(place("voices/af_bella.json"), "\(models)/voices/af_bella.json")
        XCTAssertEqual(place("G2PEncoder.mlmodelc/model.mil"), "kokoro/G2PEncoder.mlmodelc/model.mil")
        XCTAssertEqual(place("us_lexicon_cache.json"), "kokoro/us_lexicon_cache.json")
    }

    func testAListWithAMistakeIsRefused() {
        let hash = String(repeating: "a", count: 64)
        XCTAssertEqual(try VoiceFileList.parse("5 \(hash) r ANE/vocab.json").count, 1)
        for line in ["5 \(hash) x ANE/vocab.json", "0 \(hash) r a", "5 abc r a", "5 \(hash) r ../../a", "5 \(hash) r /a", "5 \(hash) r"] {
            XCTAssertThrowsError(try VoiceFileList.parse(line), line)
        }
    }
}

private final class Shares: @unchecked Sendable {
    private let lock = NSLock()
    private var shares: [Double] = []
    var last: Double? { lock.withLock { shares.max() } }
    func add(_ share: Double) { lock.withLock { shares += [share] } }
}
