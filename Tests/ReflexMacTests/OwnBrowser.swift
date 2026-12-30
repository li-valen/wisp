import CoreGraphics
import Foundation
import ImageIO
import LiveWatchCore
import ReflexCore
import ReflexMac
import WispHandsCore
@testable import WispHands

/// A Chrome of its own, without a window and with a profile that is thrown away, for the trials with real pages. Its pictures and its input go over its
/// DevTools connection, so nobody's mouse, screen or browser has any part in it.
final class OwnBrowser: NSObject, ReflexEyes, EventPosting, @unchecked Sendable {  // everything mutable is guarded by `condition`
    static let size = (width: 1600, height: 1000)
    private static let chrome = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"

    private let process = Process(), folder: URL
    private let clock = HostClock(), area: PixelRect
    private let condition = NSCondition()
    private var socket: URLSessionWebSocketTask?
    private var number = 0, answers: [Int: [String: Any]] = [:]
    private var picture: ColorPicture?, serial = 0
    private var hear: (@Sendable (ColorPicture) -> Void)?
    /// How long each picture took from its being drawn, in seconds, decoding included.
    private(set) var lateness: [Double] = []

    struct Trouble: Error { let what: String }

    init(_ page: URL, area: PixelRect) throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("wisp-reflex-\(UUID().uuidString)")
        self.area = area
        super.init()
        process.executableURL = URL(fileURLWithPath: Self.chrome)
        process.arguments = [
            "--headless=new", "--no-first-run", "--mute-audio", "--hide-scrollbars", "--user-data-dir=\(folder.path)", "--remote-debugging-port=0",
            "--window-size=\(Self.size.width),\(Self.size.height)", "--force-device-scale-factor=1", "--disable-background-networking", "--disable-component-update",
            "about:blank",
        ]
        try connect(port: try launch())
        for name in ["Page.enable", "Runtime.enable"] { call(name) }
        call("Emulation.setDeviceMetricsOverride", ["width": Self.size.width, "height": Self.size.height, "deviceScaleFactor": 1, "mobile": false])
        // Ads are seen, as in any browser, a game may be in a frame of the same site, and a click on one of them goes nowhere: a trial must not cost anybody money.
        call("Page.addScriptToEvaluateOnNewDocument", ["source": """
        new MutationObserver((_, me) => { if (!document.documentElement) return; me.disconnect(); const style = document.createElement("style");
          style.textContent = "iframe:not([src*='\(page.host ?? "-")/']):not([src^='/']):not([src^='.']), iframe[src^='//'], ins, [id*=google_ads], a[target=_blank] { pointer-events: none !important }"; document.documentElement.append(style) }).observe(document, { childList: true })
        """])
        call("Page.navigate", ["url": page.absoluteString])
        Thread.sleep(forTimeInterval: 0.5)
        call("Page.startScreencast", ["format": "jpeg", "quality": 100, "everyNthFrame": 1])
        Thread.sleep(forTimeInterval: 0.4)
        // A page from the net takes a while.
        for _ in 0..<80 where newest == nil { Thread.sleep(forTimeInterval: 0.1) }
        if newest == nil { throw Trouble(what: "no picture") }
    }

    private func launch() throws -> String {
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
        return String(text.components(separatedBy: "ws://127.0.0.1:")[1].prefix { $0.isNumber })
    }

    private func connect(port: String) throws {
        guard let list = URL(string: "http://127.0.0.1:\(port)/json"), let pages = try JSONSerialization.jsonObject(with: Data(contentsOf: list)) as? [[String: Any]],
              let address = pages.first(where: { $0["type"] as? String == "page" })?["webSocketDebuggerUrl"] as? String, let url = URL(string: address) else {
            throw Trouble(what: "no page")
        }
        let socket = URLSession(configuration: .ephemeral).webSocketTask(with: url)
        socket.maximumMessageSize = 1 << 26
        self.socket = socket
        socket.resume()
        listen()
    }

    func close() {
        send("Browser.close")
        // `waitUntilExit` has no limit, and has waited for ever.
        if !hasEnded(within: 4) { process.terminate() }
        if !hasEnded(within: 2) { kill(process.processIdentifier, SIGKILL) }
        if !hasEnded(within: 2) { print("Chrome still runs: \(process.processIdentifier)") }
        if let trace = Self.trace { try? notes.map(\.what).joined(separator: "\n").write(to: trace.appendingPathComponent("trace.txt"), atomically: true, encoding: .utf8) }
        do { try FileManager.default.removeItem(at: folder) } catch { print("The profile stayed: \(folder.path)") }
    }

    private func hasEnded(within seconds: TimeInterval) -> Bool {
        let limit = Date(timeIntervalSinceNow: seconds)
        while process.isRunning, Date() < limit { Thread.sleep(forTimeInterval: 0.05) }
        return !process.isRunning
    }

    // MARK: - Traces

    private static let trace = ProcessInfo.processInfo.environment["WISP_REFLEX_TRACE"].map { URL(fileURLWithPath: $0) }

    /// What happened when, in milliseconds since the first line, and the pictures beside it.
    private func note(_ what: @autoclosure () -> String, _ picture: Data? = nil) {
        guard let folder = Self.trace else { return }
        condition.withLock {
            let now = clock.now(), begin = notes.first?.at ?? now
            notes.append((now, "\(Int((now - begin) * 1_000))\t\(what())"))
            guard let picture, notes.count < 4_000 else { return }
            try? picture.write(to: folder.appendingPathComponent("\(Int((now - begin) * 1_000)).jpg"))
        }
    }
    private var notes: [(at: Double, what: String)] = []

    // MARK: - DevTools

    private func listen() {
        socket?.receive { [weak self] result in
            guard let self, case let .success(message) = result else { return }
            let data: Data = switch message { case let .string(text): Data(text.utf8); case let .data(data): data; @unknown default: Data() }
            if let answer = try? JSONSerialization.jsonObject(with: data) as? [String: Any] { take(answer) }
            listen()
        }
    }

    private func take(_ answer: [String: Any]) {
        if let number = answer["id"] as? Int {
            return condition.withLock {
                answers[number] = answer
                condition.broadcast()
            }
        }
        guard answer["method"] as? String == "Page.screencastFrame", let facts = answer["params"] as? [String: Any], let session = facts["sessionId"] as? Int else { return }
        send("Page.screencastFrameAck", ["sessionId": session])
        let drawn = (facts["metadata"] as? [String: Any])?["timestamp"] as? Double ?? Date().timeIntervalSince1970
        let age = max(0, Date().timeIntervalSince1970 - drawn), at = clock.now() - age
        guard let text = facts["data"] as? String, let data = Data(base64Encoded: text), let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil), let picture = ColorPicture(image, whole: Self.size, frame: area, at: at, serial: serial + 1) else { return }
        note("picture \(picture.serial), \(Int(age * 1_000)) ms old", data)
        condition.withLock { hear }?(picture)
        condition.withLock {
            (self.picture, serial) = (picture, picture.serial)
            lateness.append(clock.now() - at)
            condition.broadcast()
        }
    }

    @discardableResult
    private func send(_ method: String, _ facts: [String: Any] = [:]) -> Int {
        let number = condition.withLock { self.number += 1; return self.number }
        guard let data = try? JSONSerialization.data(withJSONObject: ["id": number, "method": method, "params": facts]) else { return number }
        socket?.send(.string(String(decoding: data, as: UTF8.self))) { _ in }
        return number
    }

    @discardableResult
    private func call(_ method: String, _ facts: [String: Any] = [:]) -> [String: Any] {
        let number = send(method, facts)
        return condition.withLock {
            while answers[number] == nil { if !condition.wait(until: Date(timeIntervalSinceNow: 5)) { return [:] } }
            return answers.removeValue(forKey: number)?["result"] as? [String: Any] ?? [:]
        }
    }

    func ask(_ script: String) -> String? { (call("Runtime.evaluate", ["expression": script, "returnByValue": true])["result"] as? [String: Any])?["value"] as? String }

    /// The page's own words and places, by the script that goes into a real browser. The way there is another one.
    func look(_ address: String) -> [SeenWords]? {
        guard let answer = ask(PageLook(address: address).call(PageEyes.source)), let sight = PageSight(answer), sight.isTelling else { return nil }
        return sight.things.filter { !$0.words.isEmpty }.map {
            SeenWords($0.words, PixelRect(x: Int($0.place.minX), y: Int($0.place.minY), width: Int($0.place.width), height: Int($0.place.height)), isButton: $0.isPressable)
        }
    }

    /// All of the page as a JPEG, as Claude gets it.
    func whole() -> Data? { (call("Page.captureScreenshot", ["format": "jpeg", "quality": 85])["data"] as? String).flatMap { Data(base64Encoded: $0) } }

    /// When something was first and last pressed, by the system's uptime.
    var firstAct: Double? { condition.withLock { acts.first } }
    var lastAct: Double? { condition.withLock { acts.last } }
    private var acts: [Double] = []

    // MARK: - ReflexEyes

    var newest: ColorPicture? { condition.withLock { picture } }
    func onPicture(_ hear: @escaping @Sendable (ColorPicture) -> Void) { condition.withLock { self.hear = hear } }
    func next(after serial: Int, until moment: Double) -> ColorPicture? {
        condition.withLock {
            while self.serial <= serial {
                let left = moment - clock.now()
                guard left > 0, condition.wait(until: Date(timeIntervalSinceNow: left)) else { break }
            }
            return self.serial > serial ? picture : nil
        }
    }

    // MARK: - EventPosting

    func post(_ event: InputEvent) throws {
        note("\(event)")
        switch event {
        case .buttonDown, .keyDown, .text: condition.withLock { acts.append(ProcessInfo.processInfo.systemUptime) }
        default: break
        }
        switch event {
        case let .move(point): mouse("mouseMoved", point, [:])
        case let .buttonDown(_, point, clicks): mouse("mousePressed", point, ["button": "left", "clickCount": clicks])
        case let .buttonUp(_, point, clicks): mouse("mouseReleased", point, ["button": "left", "clickCount": clicks])
        case let .text(text): for letter in text { key("\(letter)", code: Int("\(letter)".uppercased().utf8.first ?? 0), text: "\(letter)") }
        case let .keyDown(chord): if let (name, code, text) = Self.key(chord) { down(name, code: code, text: text) }
        case let .drag(_, point): mouse("mouseMoved", point, ["button": "left", "buttons": 1])
        case let .keyUp(chord): if let (name, code, _) = Self.key(chord) { send("Input.dispatchKeyEvent", ["key": name, "windowsVirtualKeyCode": code, "type": "keyUp"]) }
        case .scroll: break
        }
    }

    private func mouse(_ type: String, _ point: CGPoint, _ more: [String: Any]) {
        send("Input.dispatchMouseEvent", ["type": type, "x": point.x, "y": point.y].merging(more) { one, _ in one })
    }

    private func key(_ name: String, code: Int, text: String?) {
        down(name, code: code, text: text)
        send("Input.dispatchKeyEvent", ["key": name, "windowsVirtualKeyCode": code, "type": "keyUp"])
    }

    private func down(_ name: String, code: Int, text: String?) {
        let facts: [String: Any] = ["key": name, "windowsVirtualKeyCode": code]
        send("Input.dispatchKeyEvent", facts.merging(text.map { ["type": "keyDown", "text": $0] } ?? ["type": "rawKeyDown"]) { one, _ in one })
    }

    private static func key(_ chord: KeyChord) -> (String, Int, String?)? {
        switch chord.key {
        case let .character(letter): return ("\(letter)", Int("\(letter)".uppercased().utf8.first ?? 0), "\(letter)")
        case .named(.enter): return ("Enter", 13, "\r")
        case .named(.space): return (" ", 32, " ")
        case .named(.left): return ("ArrowLeft", 37, nil)
        case .named(.up): return ("ArrowUp", 38, nil)
        case .named(.right): return ("ArrowRight", 39, nil)
        case .named(.down): return ("ArrowDown", 40, nil)
        default: return nil
        }
    }
}
