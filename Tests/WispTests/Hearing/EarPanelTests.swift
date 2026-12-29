import SwiftUI
import WispCore
import XCTest
@testable import Wisp

/// The choice between Parakeet and macOS, and what the panel says about it.
@MainActor
final class EarPanelTests: EarsTestCase {
    private var rig: EarRig?
    override func tearDown() async throws {
        rig?.remove()
        try await super.tearDown()
    }

    private func panel(_ status: (EarRig) async throws -> Void) async throws -> (ears: EarSettings, window: NSWindow) {
        let rig = EarRig()
        self.rig = rig
        choosy.model = rig.model
        let ears = try ears()
        try await status(rig)
        return (ears, window(HearingSection(ears: ears).frame(width: 300).fixedSize()))
    }

    func testTheChoiceIsBesideTheMicrophoneAndTheLanguage() async throws {
        let (ears, window) = try await panel { _ in }
        XCTAssertTrue(texts(in: window).contains("Hearing"))
        XCTAssertTrue(texts(in: window).contains("Parakeet"))
        ears.hear(withMac: true)
        XCTAssertTrue(ears.choice.hearsWithMac)
        XCTAssertEqual(choosy.used.last?.hearsWithMac, true)
        XCTAssertTrue(texts(in: window).contains("macOS"))
        XCTAssertTrue(try self.ears().choice.hearsWithMac, "it is kept")
        ears.listen(for: "da")
        XCTAssertTrue(ears.choice.hearsWithMac, "another language does not change it")
    }

    func testWithoutAModelThereIsNothingToChoose() async throws {
        let window = window(HearingSection(ears: try ears()).frame(width: 300).fixedSize())
        XCTAssertFalse(texts(in: window).contains("Hearing"))
    }

    func testThePanelSaysHowFarItIs() async throws {
        let (_, window) = try await panel { rig in
            rig.source.put(Data("a trick".utf8), at: EarRig.path)
            rig.model.want(true)
            rig.model.getReady()
            try await until("it failed") { if case .failed = rig.model.status { true } else { false } }
        }
        XCTAssertTrue(texts(in: window).contains("Try again"))
        XCTAssertTrue(texts(in: window).contains { $0.hasSuffix("macOS listens.") })
    }

    func testALanguageThatParakeetDoesNotKnowIsSaid() async throws {
        choosy.ways["ja"] = .onThisMac(Locale(identifier: "ja-JP"))
        let (ears, window) = try await panel { _ in }
        ears.listen(for: "ja")
        XCTAssertTrue(texts(in: window).contains("Parakeet does not know Japanese, so macOS listens."))
        ears.hear(withMac: true)
        XCTAssertFalse(texts(in: window).contains { $0.contains("does not know") })
    }

    func testParakeetKeepsMoreLanguagesHere() async throws {
        let ready = try await EarRig.ready()
        defer { ready.remove() }
        choosy.model = ready.model
        let ears = try ears()
        func here() -> [String] { Self.languages.filter(ears.staysHere).map(\.id) }
        XCTAssertEqual(here(), ["da", "en", "de"])
        ears.hear(withMac: true)
        XCTAssertEqual(here(), ["en"])
        choosy.model = nil
        ears.hear(withMac: false)
        XCTAssertEqual(here(), ["en"], "it is not there yet")
    }

    // MARK: - Pictures

    private struct Sheet: View {
        let ears: EarSettings

        var body: some View {
            HearingSection(ears: ears)
                .padding(18).frame(width: PanelView.width).fixedSize(horizontal: false, vertical: true)
                .font(Theme.bodyFont).foregroundStyle(Theme.ink.ink.color).background { PaperSheet() }
        }
    }

    func testRenderEveryState() async throws {
        guard let path = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        let folder = URL(filePath: path)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let broken = EarRig(content: "a trick"), slow = EarRig(delay: .seconds(60)), old = EarRig(problem: "Hearing with Parakeet needs a Mac with Apple silicon.")
        let ready = try await EarRig.ready()
        for rig in [broken, slow, old] {
            rig.model.want(true)
            rig.model.getReady()
        }
        try await until("it failed") { if case .failed = broken.model.status { true } else { false } }
        try await until("it is on its way") { if case .downloading = slow.model.status { true } else { false } }
        choosy.ways["ja"] = .onThisMac(Locale(identifier: "ja-JP"))
        let scenes: [(name: String, rig: EarRig, language: String?, isMac: Bool)] = [
            ("ready", ready, nil, false), ("mac", ready, nil, true), ("japanese", ready, "ja", false), ("fetching", slow, nil, false),
            ("failed", broken, nil, false), ("unsupported", old, nil, false),
        ]
        for scene in scenes {
            choosy.model = scene.rig.model
            let ears = try ears()
            ears.look()
            await ears.settle()
            ears.listen(for: scene.language)
            if scene.isMac { ears.hear(withMac: true) }
            let picture = try bitmap(of: window(Sheet(ears: ears))).representation(using: .png, properties: [:])
            try XCTUnwrap(picture).write(to: folder.appending(path: "ears-\(scene.name).png"))
            if scene.isMac { ears.hear(withMac: false) }
        }
        for rig in [broken, slow, old, ready] { rig.remove() }
    }
}
