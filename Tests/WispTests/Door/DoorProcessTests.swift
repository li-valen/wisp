import WispCore
import WispDoor
import WispHandsCore
import XCTest
@testable import Wisp

/// The program that Claude Code starts, as a process of its own, against a Wisp in this one. It gets the folder of the test, and never the
/// user's own door.
@MainActor
final class DoorProcessTests: DoorAppCase {
    /// The real one. Without the line in `main` it would start the whole app, so that is looked at first.
    private func program(_ arguments: String...) throws -> (process: Process, input: Pipe, output: Pipe, errors: Pipe) {
        let package = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: package.appending(path: "Sources/Wisp/WispApp.swift"), encoding: .utf8)
        let (command, app) = (source.range(of: "if let command = DoorCommand(CommandLine.arguments) { exit("), source.range(of: "NSApplication.shared"))
        guard let command, let app, command.lowerBound < app.lowerBound, DoorCommand(["Wisp"] + arguments) != nil else {
            XCTFail("WispApp.main has to ask DoorCommand first. Nothing was started, because this would open Wisp itself.")
            throw WouldOpenWisp()
        }
        let (process, input, output, errors) = (Process(), Pipe(), Pipe(), Pipe())
        process.executableURL = Bundle(for: Self.self).bundleURL.deletingLastPathComponent().appending(path: "Wisp")
        process.arguments = arguments
        process.environment = [DoorAddress.folderKey: address.folder.path, DoorSender.hostKey: "com.apple.Terminal", "HOME": folder.path]
        (process.standardInput, process.standardOutput, process.standardError) = (input, output, errors)
        try process.run()
        addTeardownBlock { if process.isRunning { process.terminate() } }
        return (process, input, output, errors)
    }

    private struct WouldOpenWisp: Error {}

    private nonisolated static func read(_ pipe: Pipe) -> String { String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self) }

    /// Off the main thread, because Wisp is on it.
    private func end(_ program: (process: Process, input: Pipe, output: Pipe, errors: Pipe)) async -> (code: Int32, words: String, errors: String) {
        await withCheckedContinuation { waiter in
            DispatchQueue.global().async {
                let (words, errors) = (Self.read(program.output), Self.read(program.errors))
                program.process.waitUntilExit()
                waiter.resume(returning: (program.process.terminationStatus, words, errors))
            }
        }
    }

    // MARK: - Wisp --mcp

    /// Reads one message after the other.
    private final class Reader: @unchecked Sendable {
        private let handle: FileHandle
        private var rest = Data()
        init(_ pipe: Pipe) { handle = pipe.fileHandleForReading }

        func next() async throws -> [String: Any] {
            let line = await withCheckedContinuation { waiter in
                DispatchQueue.global().async { [self] in
                    while !rest.contains(UInt8(ascii: "\n")) {
                        let more = handle.availableData
                        guard !more.isEmpty else { break }
                        rest += more
                    }
                    let line = rest.prefix { $0 != UInt8(ascii: "\n") }
                    rest = Data(rest.dropFirst(line.count + 1))
                    waiter.resume(returning: Data(line))
                }
            }
            return try XCTUnwrap(JSONSerialization.jsonObject(with: line) as? [String: Any])
        }
    }

    func testClaudeCodeLooksActsAndHearsHowItWent() async throws {
        answer("Sure.\n@do open \"Preview\"\n@do done \"It says 404.\"")
        let hands = NotedHands()
        let app = try openApp(hands)
        let program = try program("--mcp"), reader = Reader(program.output)
        func send(_ line: String) throws { try program.input.fileHandleForWriting.write(contentsOf: Data((line + "\n").utf8)) }
        func content(_ message: [String: Any]) -> [[String: Any]] { (message["result"] as? [String: Any])?["content"] as? [[String: Any]] ?? [] }

        try send(#"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"claude-code","version":"2"}}}"#)
        let welcome = try await reader.next()
        XCTAssertEqual(((welcome["result"] as? [String: Any])?["serverInfo"] as? [String: Any])?["name"] as? String, "wisp")
        try send(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#)
        try send(#"{"jsonrpc":"2.0","id":1,"method":"tools/list"}"#)
        let tools = try await reader.next()
        XCTAssertEqual(((tools["result"] as? [String: Any])?["tools"] as? [Any])?.count, 5)

        try send(#"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"do","arguments":{"task":"Open the preview and tell me what you see"}}}"#)
        let done = try await reader.next()
        XCTAssertEqual(done["id"] as? Int, 2)
        XCTAssertEqual(content(done).compactMap { $0["text"] as? String }, ["Sure. It says 404.", "What Wisp did:\n1. open \"Preview\": done"])
        XCTAssertEqual(hands.performed.count, 1)

        try send(#"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"look"}}"#)
        let look = try await reader.next()
        XCTAssertEqual(content(look).filter { $0["type"] as? String == "image" }.count, 2)

        // Wisp is quit and opened again.
        app.door.turn(on: false)
        try send(#"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"status"}}"#)
        let closed = try await reader.next()
        XCTAssertEqual((closed["result"] as? [String: Any])?["isError"] as? Bool, true)
        app.door.turn(on: true)
        try send(#"{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"look"}}"#)
        let again = try await reader.next()
        XCTAssertEqual(content(again).filter { $0["type"] as? String == "image" }.count, 2)

        try program.input.fileHandleForWriting.close()
        let end = await end(program)
        XCTAssertEqual(end.code, 0, "It goes when Claude Code does")
        XCTAssertEqual(end.errors, "")
        await app.shutdown()
    }

    func testWhenClaudeCodeIsQuitItsTaskStops() async throws {
        answer("On it.\n@do key cmd+n\n@do key cmd+s\n@do done \"There.\"")
        let hands = NotedHands()
        hands.slows = { _ in .seconds(20) }
        let app = try openApp(hands)
        let program = try program("--mcp")
        let line = #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"do","arguments":{"task":"Make a message"}}}"# + "\n"
        try program.input.fileHandleForWriting.write(contentsOf: Data(line.utf8))
        try await eventually("it acts") { !hands.performed.isEmpty }
        program.process.interrupt()
        try await eventually("it has stopped") { !app.isActing && app.phase == .idle }
        XCTAssertEqual(hands.performed.count, 1)
        await app.shutdown()
    }

    // MARK: - Wisp --do

    func testTheTerminalGetsTheAnswer() async throws {
        answer("Two owls on a branch.\n@do scroll down 3\n@do done \"There is a third one further down.\"")
        let app = try openApp()
        let end = await end(try program("--do", "What", "is on the screen?"))
        XCTAssertEqual(end.words, "Two owls on a branch. There is a third one further down.\n", "Without the steps: nobody asked for those")
        XCTAssertEqual(end.errors, "")
        XCTAssertEqual(end.code, 0)
        XCTAssertTrue(try sent(0).prompt.contains("this comes from Terminal"))
        XCTAssertTrue(try sent(0).prompt.hasSuffix("What is on the screen?"))
        await app.shutdown()
    }

    func testWithoutWispTheTerminalSaysWhatToDo() async throws {
        let closed = await end(try program("--do", "Open Notes"))
        XCTAssertEqual(closed.code, 1)
        XCTAssertEqual(closed.words, "")
        XCTAssertEqual(closed.errors, DoorProblem.closed.localizedDescription + "\n")
        let nothing = await end(try program("--do"))
        XCTAssertEqual(nothing.code, 64)
        XCTAssertTrue(nothing.errors.contains("Wisp --do \"open Notes"))
    }
}
