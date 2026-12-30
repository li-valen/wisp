import Foundation
import XCTest
@testable import WispHands
@testable import WispHandsCore

/// A real browser engine with a page of a test's own in it.
@MainActor
protocol PageEngine {
    var address: String { get }
    /// As a browser runs a script for another app: beside the page's own code, as Safari, or apart from it, as Chromium.
    func answer(_ script: String) async throws -> String
    /// Asks the page's own code.
    func say(_ code: String) async throws -> String
}

extension PageEngine {
    func does(_ act: PageDeed.Act, _ kind: ElementKind? = nil, _ name: String = "", at spot: PageDeed.Spot? = nil, staysHere: Bool = false, in other: String? = nil) async throws -> PageAnswer? {
        var place = spot
        if place == nil { place = .path(try await path(to: name)) }
        let text = try await answer(PageDeed(act, on: kind, called: name, staysHere: staysHere).call(PageMoves.source, at: XCTUnwrap(place), in: other ?? address))
        return PageAnswer(text)
    }

    func state(_ act: PageDeed.Act, _ kind: ElementKind? = nil, _ name: String = "", at spot: PageDeed.Spot? = nil, staysHere: Bool = false) async throws -> PageAnswer.State? {
        try await does(act, kind, name, at: spot, staysHere: staysHere)?.state
    }

    func sight() async throws -> TabSight {
        let text = try await answer(TabLook().call(TabEyes.source))
        return try XCTUnwrap(TabSight(text), String(text.prefix(300)))
    }

    func path(to name: String) async throws -> String {
        let all = try await sight().things.filter { $0.name == name && !$0.key.contains("t") }
        XCTAssertEqual(all.count, 1, name)
        return try XCTUnwrap(all.first?.key, name)
    }

    /// Where the middle of that element is, as a part of the page.
    func place(of id: String) async throws -> PageDeed.Spot {
        let text = try await say("(() => { const e = document.getElementById('\(id)').getBoundingClientRect(); return (e.left + e.width / 2) / innerWidth + ' ' + (e.top + e.height / 2) / innerHeight })()")
        let parts = text.split(separator: " ").compactMap { Double($0) }
        return .place(x: parts[0], y: parts[1])
    }

    var log: String { get async throws { try await say("log.splice(0).join(' ')") } }
}

/// WebKit without a window.
struct WebKitEngine: PageEngine {
    let window: PageWindow, isApart: Bool
    var address = "page://one/start"

    func answer(_ script: String) async throws -> String { try await window.run(script, isApart: isApart) }
    func say(_ code: String) async throws -> String { try await window.run("'' + (\(code))", isApart: false) }
}

/// A Chrome of the test's own, without a window and with a profile that is thrown away. It is asked over its DevTools connection, in a world apart from the page.
final class ChromeEngine: PageEngine, @unchecked Sendable {  // used by one test at a time
    private static let chrome = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
    /// It starts a program of its own and takes some seconds, so it only runs when somebody asks for it.
    static var isWanted: Bool { ProcessInfo.processInfo.environment["WISP_OWN_CHROME"] != nil && FileManager.default.isExecutableFile(atPath: chrome) }
    struct Trouble: Error { let what: String }

    var pid: pid_t { process.processIdentifier }
    private let process = Process(), folder: URL, socket: URLSessionWebSocketTask
    private var number = 0, world = 0
    let address: String

    init(_ html: String) async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("wisp-page-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let page = folder.appendingPathComponent("start.html")
        try Data(html.utf8).write(to: page)
        // As the person turns it on in the menu.
        let settings = folder.appendingPathComponent("profile/Default")
        try FileManager.default.createDirectory(at: settings, withIntermediateDirectories: true)
        try Data(#"{"browser":{"allow_javascript_apple_events":true}}"#.utf8).write(to: settings.appendingPathComponent("Preferences"))
        process.executableURL = URL(fileURLWithPath: Self.chrome)
        process.arguments = [
            "--headless=new", "--no-first-run", "--mute-audio", "--user-data-dir=\(folder.path)/profile", "--remote-debugging-port=0", "--window-size=1000,700",
            "--force-device-scale-factor=1", "--disable-background-networking", "--disable-component-update", "--allow-file-access-from-files", page.absoluteString,
        ]
        let pipe = Pipe()
        (process.standardError, process.standardOutput) = (pipe, FileHandle.nullDevice)
        try process.run()
        var text = ""
        while !text.contains("/devtools/browser/") {
            let more = pipe.fileHandleForReading.availableData
            if more.isEmpty { throw Trouble(what: "Chrome has ended") }
            text += String(decoding: more, as: UTF8.self)
        }
        pipe.fileHandleForReading.readabilityHandler = { _ = $0.availableData }
        let port = String(text.components(separatedBy: "ws://127.0.0.1:")[1].prefix { $0.isNumber })
        var found: URL?
        for _ in 0..<50 where found == nil {
            let list = try await URLSession.shared.data(from: XCTUnwrap(URL(string: "http://127.0.0.1:\(port)/json"))).0
            let pages = try JSONSerialization.jsonObject(with: list) as? [[String: Any]] ?? []
            found = (pages.first { ($0["url"] as? String)?.hasPrefix("file:") == true }?["webSocketDebuggerUrl"] as? String).flatMap(URL.init)
            if found == nil { try await Task.sleep(for: .milliseconds(100)) }
        }
        socket = URLSession.shared.webSocketTask(with: try XCTUnwrap(found))
        socket.maximumMessageSize = 1 << 24
        socket.resume()
        address = page.absoluteString
        for _ in 0..<50 where try await say("document.readyState") != "complete" { try await Task.sleep(for: .milliseconds(50)) }
        try await findWorld()
    }

    private func findWorld() async throws {
        let tree = try await call("Page.getFrameTree")["frameTree"] as? [String: Any], frame = (tree?["frame"] as? [String: Any])?["id"] as? String
        world = try await call("Page.createIsolatedWorld", ["frameId": frame ?? "", "worldName": "wisp"])["executionContextId"] as? Int ?? 0
    }

    func call(_ method: String, _ facts: [String: Any] = [:]) async throws -> [String: Any] {
        number += 1
        let mine = number, data = try JSONSerialization.data(withJSONObject: ["id": mine, "method": method, "params": facts])
        try await socket.send(.string(String(decoding: data, as: UTF8.self)))
        while true {
            let answer: Data = switch try await socket.receive() { case let .string(text): Data(text.utf8); case let .data(data): data; @unknown default: Data() }
            guard let facts = try JSONSerialization.jsonObject(with: answer) as? [String: Any], facts["id"] as? Int == mine else { continue }
            return facts["result"] as? [String: Any] ?? [:]
        }
    }

    private func evaluate(_ script: String, _ more: [String: Any]) async throws -> String {
        let result = try await call("Runtime.evaluate", ["expression": script, "returnByValue": true].merging(more) { one, _ in one })
        guard let text = (result["result"] as? [String: Any])?["value"] as? String else { throw Trouble(what: "\(result)") }
        return text
    }

    func answer(_ script: String) async throws -> String { try await evaluate(script, ["contextId": world]) }
    func say(_ code: String) async throws -> String { try await evaluate("'' + (\(code))", [:]) }

    func close() {
        socket.cancel()
        process.terminate()
        let limit = Date(timeIntervalSinceNow: 4)
        while process.isRunning, Date() < limit { Thread.sleep(forTimeInterval: 0.05) }
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        do { try FileManager.default.removeItem(at: folder) } catch { print("The profile stayed: \(folder.path)") }
    }
}
