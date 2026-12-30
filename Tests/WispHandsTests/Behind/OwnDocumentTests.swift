import Foundation
import WispHandsCore
import XCTest
@testable import WispHands

final class OwnDocumentTests: XCTestCase {
    private var folder = URL(fileURLWithPath: "/")
    private let app = URL(fileURLWithPath: "/System/Applications/TextEdit.app")

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "wisp-document-\(UUID().uuidString)").resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    private func file(_ name: String, mode: Int = 0o644) throws -> URL {
        let url = folder.appending(path: name)
        try Data("Hello".utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
        return url
    }

    private func opened(_ url: URL, in app: URL?, canOpen: Bool = true) throws -> Workspace.Item? {
        try OwnDocument.at(url.path, for: app) { _, _ in canOpen }
    }

    func testADocumentOpensInTheAppOfTheTask() throws {
        let text = try file("Notes.txt")
        XCTAssertEqual(try opened(text, in: app), .document(text, in: app))
        XCTAssertNil(try opened(folder, in: app), "that is for the Finder")
        XCTAssertNil(try opened(folder.appending(path: "None.txt"), in: app))
    }

    func testNothingThatCouldRunIsOpened() throws {
        for (name, mode) in [("run.command", 0o755), ("Notes.txt", 0o755), ("run.sh", 0o644), ("Tool.app", 0o644), (".secret.txt", 0o644), ("Disk.dmg", 0o644)] {
            XCTAssertThrowsError(try opened(try file(name, mode: mode), in: app), name)
        }
    }

    func testNotEveryAppGetsOne() throws {
        let text = try file("Notes.txt")
        XCTAssertNil(try opened(text, in: nil), "without a task it is no folder, as before")
        XCTAssertThrowsError(try opened(text, in: app, canOpen: false))
        XCTAssertThrowsError(try opened(text, in: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")))
    }

    func testWhatWasDownloadedIsLeftToThePerson() throws {
        var text = try file("Notes.txt"), values = URLResourceValues()
        values.quarantineProperties = [kLSQuarantineAgentNameKey as String: "Test", kLSQuarantineTypeKey as String: kLSQuarantineTypeWebDownload as String]
        try text.setResourceValues(values)
        XCTAssertThrowsError(try opened(text, in: app))
    }
}
