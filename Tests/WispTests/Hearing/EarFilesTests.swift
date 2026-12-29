import XCTest
@testable import Wisp

/// The files of the model that Wisp hears with: which they are, and where they lie.
final class EarFilesTests: XCTestCase {
    func testTheListsAreWhole() {
        for (list, count, joint) in [(EarFileList.european, 18, "JointDecisionv3"), (.english, 21, "JointDecision")] {
            let files = list.files
            XCTAssertEqual(files.count, count)
            XCTAssertEqual(Set(files.map(\.place)).count, count)
            XCTAssertEqual(files.map(\.size).reduce(0, +), list.downloadSize)
            for part in ["Preprocessor", "Encoder", "Decoder", joint] {
                for file in ["coremldata.bin", "model.mil", "weights/weight.bin"] {
                    XCTAssertTrue(files.contains { $0.path == "\(part).mlmodelc/\(file)" }, "\(part)/\(file)")
                }
            }
        }
    }

    func testTheyComeFromFixedPlacesAtFixedRevisions() throws {
        let places = [
            ("parakeet-ultra-coreml", "95eaa59a39d4394f047a4dc5cce480388a60d1b6", EarFileList.of(.european)),
            ("parakeet-tdt-0.6b-v2-coreml", "ee09c569f73759e6d44c9bd16766f477b2b36d39", EarFileList.of(.english)),
        ]
        for (name, revision, list) in places {
            for file in list.files {
                XCTAssertEqual(try file.address.absoluteString, "https://huggingface.co/FluidInference/\(name)/resolve/\(revision)/\(file.path)")
                XCTAssertEqual(file.place, "\(name)/\(file.path)")
            }
            XCTAssertEqual(list.modelFolder, name)
        }
        XCTAssertNotEqual(EarFileList.standardFolder(for: .english), EarFileList.standardFolder(for: .european), "each has a note of its own that says it was checked")
    }

    /// The steps that turn the voice's files into what FluidAudio reads have no business here.
    func testTheStoreAddsNothingToThem() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "wisp-ears-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let content = Data("weights".utf8)
        var file = VoiceFile.sample("Encoder.mlmodelc/weights/weight.bin", content)
        file.repository = EarFileList.european.repository
        let store = VoiceStore(folder: folder, files: [file])
        try await store.complete(from: FakeSource([file.path: content])) { _ in }
        let isComplete = await store.isComplete
        XCTAssertTrue(isComplete)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted(), ["checked", "parakeet-ultra-coreml"])
        XCTAssertEqual(try Data(contentsOf: folder.appending(path: file.place)), content)
    }
}
