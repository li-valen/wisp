import XCTest
@testable import Wisp

/// The files of the model that Wisp hears with: which they are, and where they lie.
final class EarFilesTests: XCTestCase {
    func testTheListIsWhole() {
        let files = EarFileList.files
        XCTAssertEqual(files.count, 18)
        XCTAssertEqual(Set(files.map(\.place)).count, 18)
        XCTAssertEqual(files.map(\.size).reduce(0, +), EarFileList.downloadSize)
        for part in ["Preprocessor.mlmodelc", "Encoder.mlmodelc", "Decoder.mlmodelc", "JointDecisionv3.mlmodelc"] {
            for file in ["coremldata.bin", "model.mil", "weights/weight.bin"] {
                XCTAssertTrue(files.contains { $0.path == "\(part)/\(file)" }, "\(part)/\(file)")
            }
        }
    }

    func testTheyComeFromOnePlaceAtAFixedRevision() throws {
        for file in EarFileList.files {
            XCTAssertEqual(
                try file.address.absoluteString, "https://huggingface.co/FluidInference/parakeet-ultra-coreml/resolve/95eaa59a39d4394f047a4dc5cce480388a60d1b6/\(file.path)"
            )
            XCTAssertEqual(file.place, "parakeet-ultra-coreml/\(file.path)")
        }
        XCTAssertEqual(EarFileList.modelFolder, "parakeet-ultra-coreml")
    }

    /// The steps that turn the voice's files into what FluidAudio reads have no business here.
    func testTheStoreAddsNothingToThem() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "wisp-ears-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let content = Data("weights".utf8)
        var file = VoiceFile.sample("Encoder.mlmodelc/weights/weight.bin", content)
        file.repository = EarFileList.repository
        let store = VoiceStore(folder: folder, files: [file])
        try await store.complete(from: FakeSource([file.path: content])) { _ in }
        let isComplete = await store.isComplete
        XCTAssertTrue(isComplete)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted(), ["checked", "parakeet-ultra-coreml"])
        XCTAssertEqual(try Data(contentsOf: folder.appending(path: file.place)), content)
    }
}
