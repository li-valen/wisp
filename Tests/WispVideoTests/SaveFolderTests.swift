import XCTest
@testable import WispVideo

final class SaveFolderTests: XCTestCase {
    func testNothingIsEverReplaced() throws {
        let folder = Folder()
        for _ in 1 ... 3 { try folder.saving.save(Data([1]), title: "Board", type: "png") }
        XCTAssertEqual(try folder.files(), ["Board 2.png", "Board 3.png", "Board.png"])
    }

    func testAFileIsMovedIntoTheFolderInOneGo() throws {
        let folder = Folder()
        let made = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try Data([1, 2]).write(to: made)
        try folder.saving.save(Data([1]), title: "Film", type: "mp4")
        let file = try folder.saving.take(made, title: "Film", type: "mp4")
        XCTAssertEqual(file.lastPathComponent, "Film 2.mp4")
        XCTAssertEqual(try Data(contentsOf: file).count, 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: made.path))
    }

    func testTheReasonIsSaid() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try Data().write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertThrowsError(try SaveFolder(file.appending(path: "inside")).save(Data(), title: "a", type: "png")) { error in
            XCTAssertTrue(error.localizedDescription.hasPrefix("The folder cannot be used."), error.localizedDescription)
        }
    }

    func testNamesAreFitForAFile() throws {
        let day = try XCTUnwrap(Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 12)))
        XCTAssertEqual(SaveFolder.name("What is 1/x: a \"pole\"?", "mp4", 1, on: day), "2026-12-07 What is 1 x a pole.mp4")
        XCTAssertEqual(SaveFolder.name(" \n", "png", 2, on: day), "2026-12-07 Board 2.png")
        XCTAssertEqual(SaveFolder.name("..", "png", 1, on: day), "2026-12-07 Board.png")
        XCTAssertLessThan(SaveFolder.name(String(repeating: "Lang ", count: 90), "png", 1, on: day).utf8.count, 255)
    }
}
