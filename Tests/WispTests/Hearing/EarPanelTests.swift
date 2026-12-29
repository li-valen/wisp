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
}
