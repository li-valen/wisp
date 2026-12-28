import XCTest
@testable import Wisp

/// `Senses.live` has a voice, real hands and the person's own files, so no test may make one. But several features add to it, and without its line a
/// feature is off in the app while every other test still passes. So this reads the file.
@MainActor
final class AppPartsTests: XCTestCase {
    func testTheAppHasEveryPartOfTheMac() throws {
        let package = (0 ..< 4).reduce(URL(filePath: #filePath)) { file, _ in file.deletingLastPathComponent() }
        let file = try String(contentsOf: package.appending(path: "Sources/Wisp/Senses.swift"), encoding: .utf8)
        let live = try XCTUnwrap(file.components(separatedBy: "static var live: Senses").last)
        for part in [
            "liveWithoutEarParts.with(.mac)", "Speaker(natural: NaturalVoice())", "proofs: .live", "BoardShelf(folder: BoardShelf.standardFolder)",
            "Diary(folder: Diary.standardFolder)", "memory: .live", "LoginItem(.mac)", "Hearing { SoundOutput.isSilent() }", "early: .real()", "AccessibilityAccess.isGranted", "waking: WindowStream(",
            "PageReader(MacPages(), told: .saved(in: .standard))", "isBrowserInFront: { FrontApp.isBrowser() }", "confirmRisk: RiskPanel().ask",
        ] {
            XCTAssertTrue(live.contains(part), part)
        }
    }
}
