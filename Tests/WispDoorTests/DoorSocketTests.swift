import XCTest
@testable import WispDoor

/// Who can open the file, and what happens to one that is there already.
final class DoorSocketTests: DoorTestCase {
    private func mode(_ path: String) throws -> Int {
        try XCTUnwrap(FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int)
    }

    func testOnlyTheOwnerCanOpenTheFileAndItsFolder() throws {
        try FileManager.default.createDirectory(at: address.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
        let door = try listener()
        XCTAssertEqual(try mode(address.folder.path), 0o700, "Also if it was open to others before")
        XCTAssertEqual(try mode(address.path), 0o600)
        door.close()
        XCTAssertFalse(FileManager.default.fileExists(atPath: address.path), "Nothing is left once the switch is off")
    }

    func testWhatACrashHasLeftIsReplaced() async throws {
        close(try address.listen())
        XCTAssertTrue(FileManager.default.fileExists(atPath: address.path))
        XCTAssertThrowsError(try address.connect()) { XCTAssertEqual($0 as? DoorProblem, .closed) }
        let door = try listener()
        let answer = await DoorClient(at: address).call(.look, by: sender)
        XCTAssertEqual(answer.text, "Yes.")
        door.close()
    }

    func testAFileOfSomebodyElseIsNotDeleted() throws {
        try FileManager.default.createDirectory(at: address.folder, withIntermediateDirectories: true)
        try Data("mine".utf8).write(to: URL(filePath: address.path))
        XCTAssertThrowsError(try listener())
        XCTAssertEqual(try String(contentsOfFile: address.path, encoding: .utf8), "mine")
    }

    func testAFolderThatIsALinkToElsewhereIsNotUsed() throws {
        let other = address.folder.appendingPathExtension("other")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
        // The link first: once it leads nowhere, `tearDown` does not see it.
        defer { for item in [address.folder, other] { XCTAssertNoThrow(try FileManager.default.removeItem(at: item)) } }
        try FileManager.default.createSymbolicLink(at: address.folder, withDestinationURL: other)
        XCTAssertThrowsError(try listener())
        XCTAssertEqual(try mode(other.path), 0o755)
    }

    func testASecondWispDoesNotTakeTheDoorAway() async throws {
        let first = try listener()
        XCTAssertThrowsError(try listener()) { XCTAssertEqual($0 as? DoorProblem, .taken) }
        let answer = await DoorClient(at: address).call(.look, by: sender)
        XCTAssertEqual(answer.text, "Yes.", "The first one is still there")
        first.close()
    }

    func testAPathThatMacOSCannotTakeIsAProblemInWords() throws {
        let deep = DoorAddress(folder: address.folder.appending(path: String(repeating: "a", count: 90)))
        XCTAssertThrowsError(try deep.listen()) { XCTAssertEqual($0 as? DoorProblem, .tooLongPath) }
        XCTAssertLessThan(DoorAddress.standard.path.utf8.count, 80, "There is room for long names of people")
    }

    func testMacOSSaysWhoseProgramItIs() throws {
        var ends: [Int32] = [0, 0]
        XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &ends), 0)
        defer { ends.forEach { close($0) } }
        XCTAssertEqual(DoorAddress.user(at: ends[0]), geteuid())
        XCTAssertEqual(DoorAddress.process(at: ends[0]), getpid())
        XCTAssertNil(DoorAddress.user(at: -1))
    }

    func testTheFolderCanBeAnotherOneForTests() {
        XCTAssertEqual(DoorAddress.current(["WISP_DOOR": "/tmp/x"]).folder.path, "/tmp/x")
        XCTAssertEqual(DoorAddress.current([:]), .standard)
        XCTAssertTrue(DoorAddress.standard.folder.path.hasSuffix("/Library/Application Support/Wisp/door"))
    }
}
