import Foundation

/// A Chrome of its own without a window, with a profile that is thrown away. Everything goes over its DevTools connection, so neither the screen nor the mouse
/// of the person is touched.
final class Chrome: @unchecked Sendable {
    static let size = (width: 1512, height: 982)
    private static let program = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"

    private let process = Process(), profile: URL
    private let session = URLSession(configuration: .ephemeral)
    private var socket: URLSessionWebSocketTask?
    private let answered = NSCondition()
    private var number = 0, answers: [Int: [String: Any]] = [:]
    private var hear: (String, [String: Any]) -> Void = { _, _ in }

    init(in folder: URL) throws {
        profile = folder.appending(path: "chrome-\(getpid())")
        process.executableURL = URL(fileURLWithPath: Self.program)
        process.arguments = [
            "--headless=new", "--no-first-run", "--mute-audio", "--hide-scrollbars", "--user-data-dir=\(profile.path)", "--remote-debugging-port=0",
            "--window-size=\(Self.size.width),\(Self.size.height)", "--force-device-scale-factor=1", "--disable-background-networking",
            "--disable-component-update", "about:blank",
        ]
        let says = Pipe()
        (process.standardError, process.standardOutput) = (says, FileHandle.nullDevice)
        try process.run()
        guard let port = Self.port(says.fileHandleForReading) else { throw Trouble(what: "Chrome did not say its port") }
        says.fileHandleForReading.readabilityHandler = { _ = $0.availableData }
        let pages = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(string: "http://127.0.0.1:\(port)/json")!)) as? [[String: Any]] ?? []
        let page = pages.first { $0["type"] as? String == "page" }?["webSocketDebuggerUrl"] as? String
        guard let address = page.flatMap({ URL(string: $0) }) else { throw Trouble(what: "no page") }
        let socket = session.webSocketTask(with: address)
        socket.maximumMessageSize = 1 << 26
        socket.resume()
        self.socket = socket
        listen()
    }

    struct Trouble: Error { let what: String }

    private static func port(_ file: FileHandle) -> Int? {
        var text = ""
        while !text.contains("/devtools/browser/") {
            let data = file.availableData
            if data.isEmpty { return nil }
            text += String(decoding: data, as: UTF8.self)
        }
        return Int(text.components(separatedBy: "ws://127.0.0.1:")[1].prefix { $0.isNumber })
    }

    /// Hears of every event, on the thread of the connection.
    func onEvent(_ hear: @escaping (String, [String: Any]) -> Void) { self.hear = hear }

    private func listen() {
        socket?.receive { [weak self] result in
            guard let self, case let .success(message) = result else { return }
            let data: Data = switch message { case let .string(text): Data(text.utf8); case let .data(data): data; @unknown default: Data() }
            if let said = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let id = said["id"] as? Int {
                    self.answered.withLock { self.answers[id] = said; self.answered.broadcast() }
                } else if let method = said["method"] as? String {
                    hear(method, said["params"] as? [String: Any] ?? [:])
                }
            }
            listen()
        }
    }

    /// Goes out at once, and nobody waits for the answer.
    @discardableResult
    func send(_ method: String, _ values: [String: Any] = [:]) -> Int {
        let id = answered.withLock { self.number += 1; return self.number }
        guard let data = try? JSONSerialization.data(withJSONObject: ["id": id, "method": method, "params": values]) else { return id }
        socket?.send(.string(String(decoding: data, as: UTF8.self))) { _ in }
        return id
    }

    @discardableResult
    func call(_ method: String, _ values: [String: Any] = [:]) -> [String: Any] {
        let id = send(method, values)
        answered.lock()
        defer { answered.unlock() }
        while answers[id] == nil { if !answered.wait(until: Date(timeIntervalSinceNow: 5)) { return [:] } }
        return answers.removeValue(forKey: id)?["result"] as? [String: Any] ?? [:]
    }

    /// The value of an expression in the page, as JSON text.
    func value(_ expression: String) -> String? {
        (call("Runtime.evaluate", ["expression": "JSON.stringify(\(expression))", "returnByValue": true])["result"] as? [String: Any])?["value"] as? String
    }

    func open(_ address: String) {
        call("Page.enable")
        call("Runtime.enable")
        call("Emulation.setDeviceMetricsOverride", ["width": Self.size.width, "height": Self.size.height, "deviceScaleFactor": 1, "mobile": false])
        call("Page.navigate", ["url": address])
        for _ in 0..<100 where value("document.readyState") != "\"complete\"" { Thread.sleep(forTimeInterval: 0.02) }
        Thread.sleep(forTimeInterval: 0.15)
    }

    /// The page as Claude gets it.
    func picture() -> Data? { (call("Page.captureScreenshot", ["format": "jpeg", "quality": 80])["data"] as? String).flatMap { Data(base64Encoded: $0) } }

    func close() {
        send("Browser.close")
        for _ in 0..<80 where process.isRunning { Thread.sleep(forTimeInterval: 0.05) }
        if process.isRunning { process.terminate() }
        process.waitUntilExit()
        try? FileManager.default.removeItem(at: profile)
    }
}
