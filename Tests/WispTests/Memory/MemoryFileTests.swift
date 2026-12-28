import WispCore
import XCTest
@testable import Wisp

/// The file: private, never half written, and never overwritten when it cannot be read.
@MainActor
final class MemoryFileTests: MemoryTestCase {
    private func keep(_ texts: String..., in memory: Memory) throws {
        for text in texts { try memory.keep(text, in: nil) }
    }

    private func permissions(of url: URL) throws -> Int {
        try XCTUnwrap(try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int)
    }

    func testItIsThereAfterARestart() throws {
        let memory = memory()
        try keep("I use Arc", "Call me Sam", in: memory)
        try memory.keep("I sign with Best, Sam", in: Self.mail)
        let next = self.memory()
        XCTAssertEqual(next.kept, memory.kept)
        XCTAssertEqual(next.listed, memory.kept)
        XCTAssertEqual(next.instructions, memory.instructions)
        XCTAssertTrue(next.instructions.contains("- I use Arc"))
        XCTAssertNil(next.last, "Nothing was said to this one")
    }

    func testOnlyThePersonCanReadIt() throws {
        try keep("I use Arc", in: memory())
        XCTAssertEqual(try permissions(of: file), 0o600)
        XCTAssertEqual(try permissions(of: file.deletingLastPathComponent()), 0o700)
        try keep("Call me Sam", in: memory())
        XCTAssertEqual(try permissions(of: file), 0o600)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path), ["memory.json"], "no draft stays")
    }

    func testNothingKeptMeansNoFile() throws {
        let memory = memory()
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.deletingLastPathComponent().path))
        try keep("I use Arc", in: memory)
        try memory.forget([.fact("I use Arc")])
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        try memory.forget([.fact("I use Arc")])
    }

    func testAFileThatCannotBeReadIsLeftAlone() throws {
        for text in ["{ \"version\": 1, \"facts\": [\"I use", "{ \"version\": 7 }"] {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
            let memory = memory()
            XCTAssertFalse(memory.isReadable)
            XCTAssertEqual(memory.problem, "I can't read what I kept before. I left the file alone.")
            XCTAssertThrowsError(try keep("I use Arc", in: memory))
            XCTAssertThrowsError(try memory.forget([.fact("I use Arc")]))
            XCTAssertEqual(String(decoding: try Data(contentsOf: file), as: UTF8.self), text)
        }
    }

    func testStartingOverPutsItAside() throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("no JSON".utf8).write(to: file)
        let memory = memory()
        memory.startOver()
        XCTAssertTrue(memory.isReadable)
        XCTAssertNil(memory.problem)
        try keep("I use Arc", in: memory)
        let folder = file.deletingLastPathComponent()
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        XCTAssertEqual(files.count, 2)
        let old = try XCTUnwrap(files.first { $0.lastPathComponent != "memory.json" })
        XCTAssertEqual(try Data(contentsOf: old), Data("no JSON".utf8))
    }

    /// Whoever hears "okay" can rely on it.
    func testWhatCannotBeWrittenIsNotKept() throws {
        let memory = memory()
        try keep("I use Arc", in: memory)
        let folder = file.deletingLastPathComponent()
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) }
        XCTAssertThrowsError(try keep("Call me Sam", in: memory)) { XCTAssertTrue($0.localizedDescription.hasPrefix("I couldn't write that down.")) }
        XCTAssertEqual(memory.kept.facts, ["I use Arc"])
        XCTAssertNotNil(memory.problem)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        try keep("Call me Sam", in: memory)
        XCTAssertNil(memory.problem, "It works again")
    }

    // MARK: - The list in the panel

    func testWhatIsCrossedOffStaysInItsPlaceUntilTheListIsClosed() throws {
        let memory = memory()
        try keep("I use Arc", "Call me Sam", "Answer in French", in: memory)
        try memory.forget([.fact("I use Arc")])
        try memory.forget([.fact("Answer in French")])
        XCTAssertEqual(memory.listed.facts, ["I use Arc", "Call me Sam", "Answer in French"], "Nothing moves under the pointer")
        XCTAssertEqual(memory.listed.places.map(memory.isCrossedOff), [true, false, true])
        XCTAssertEqual(self.memory().kept.facts, ["Call me Sam"], "It is gone from the disk at once")

        try memory.bringBack(.fact("I use Arc"))
        XCTAssertEqual(memory.kept.facts, ["I use Arc", "Call me Sam"], "In its old place")
        XCTAssertEqual(self.memory().kept.facts, ["I use Arc", "Call me Sam"])
        memory.closed()
        XCTAssertEqual(memory.listed.facts, ["I use Arc", "Call me Sam"])
    }

    func testSomethingNewEndsUndo() throws {
        let memory = memory()
        try keep("I use Arc", in: memory)
        try memory.forget([.fact("I use Arc")])
        try keep("Call me Sam", in: memory)
        XCTAssertEqual(memory.listed.facts, ["Call me Sam"])
    }

    /// The old name is there with Undo. There is only one, so bringing it back crosses off the new one.
    func testTheOldNameCanBeBroughtBackOnTheList() throws {
        let memory = memory()
        try keep("Call me Sam", "I use Arc", "Call me Max", in: memory)
        XCTAssertEqual(memory.listed.facts, ["Call me Sam", "I use Arc", "Call me Max"])
        XCTAssertEqual(memory.listed.places.map(memory.isCrossedOff), [true, false, false])
        try memory.bringBack(.fact("Call me Sam"))
        XCTAssertEqual(memory.listed.places.map(memory.isCrossedOff), [false, false, true])
        XCTAssertEqual(self.memory().kept.facts, ["Call me Sam", "I use Arc"])
        try memory.bringBack(.fact("Call me Max"))
        XCTAssertEqual(self.memory().kept.facts, ["I use Arc", "Call me Max"])
        memory.closed()
        XCTAssertEqual(memory.listed.facts, ["I use Arc", "Call me Max"])
    }

    /// What was crossed off by hand after the new name stays crossed off.
    func testForgetThatLeavesTheRestAlone() throws {
        let memory = memory()
        try keep("Call me Sam", "I use Arc", "Call me Max", in: memory)
        try memory.forget([.fact("I use Arc")])
        XCTAssertEqual(try memory.forgetLast(), .fact("Call me Max"))
        XCTAssertEqual(memory.kept.facts, [])
        XCTAssertNil(try memory.forgetLast())
        try keep("I use Arc", "I like tea", "I use Arc", in: memory)
        XCTAssertEqual(try memory.forgetLast(), .fact("I use Arc"), "Said twice, and forgotten altogether")
        XCTAssertEqual(memory.kept.facts, ["I like tea"])
    }

    func testWithoutAFileNothingIsWritten() throws {
        let memory = Memory()
        try keep("I use Arc", in: memory)
        XCTAssertEqual(memory.kept.facts, ["I use Arc"])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["config dir"])
        XCTAssertEqual(Memory.standardFile.path, URL.applicationSupportDirectory.path + "/Wisp/memory.json")
    }
}
