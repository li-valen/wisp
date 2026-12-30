import CoreGraphics
import Foundation
import ImageIO
import LiveWatchCore
import WispHandsFakes
import XCTest
@testable import ReflexCore
@testable import WispHandsCore

// A whole task in a browser of its own: the real loop, steps and reflexes, and a program outside that asks Claude, or gives written answers.

/// Hands each turn to a program as a line of JSON, and reads the reply from it in pieces.
final class OutsideBrain: HandsBrain, @unchecked Sendable {  // everything mutable is guarded by `lock`
    private let process = Process(), input = Pipe(), output = Pipe()
    private let lock = NSLock(), clock = HostClockNow()
    private var asked = 0, first: Double?, texts: [String] = []

    init(_ command: String) throws {
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-c", command]
        (process.standardInput, process.standardOutput) = (input, output)
        try process.run()
    }

    var requests: Int { lock.withLock { asked } }
    var begun: Double? { lock.withLock { first } }
    var replies: [String] { lock.withLock { texts } }
    func close() {
        try? input.fileHandleForWriting.close()
        process.waitUntilExit()
    }

    /// Only one reply is read at a time. One that nobody listens to any more, because a step of it failed, is read to its end first.
    private func isRead() async { while lock.withLock({ isReading }) { try? await Task.sleep(for: .milliseconds(5)) } }
    private var isReading = false

    func reply(to turn: HandsTurn) async throws -> AsyncThrowingStream<String, Error> {
        await isRead()
        lock.withLock { isReading = true }
        lock.withLock { (asked, first) = (asked + 1, first ?? clock.now()) }
        let pictures = turn.look.pictures.map { ["jpeg": $0.jpeg.base64EncodedString(), "label": $0.label] }
        let data = try JSONSerialization.data(withJSONObject: ["text": HandsPrompt.message(for: turn), "pictures": pictures])
        try input.fileHandleForWriting.write(contentsOf: data + Data("\n".utf8))
        let lines = output.fileHandleForReading
        return AsyncThrowingStream { [self] continuation in
            let thread = Thread {
                defer { self.lock.withLock { self.isReading = false } }
                var (rest, text) = (Data(), "")
                while true {
                    while let end = rest.firstIndex(of: 10) {
                        let line = rest[rest.startIndex..<end]
                        rest = Data(rest[rest.index(after: end)...])
                        guard let piece = try? JSONSerialization.jsonObject(with: line) as? [String: Any], let words = piece["c"] as? String else {
                            self.lock.withLock { self.texts.append(text) }
                            return continuation.finish()
                        }
                        text += words
                        continuation.yield(words)
                    }
                    let more = lines.availableData
                    if more.isEmpty { return continuation.finish() }
                    rest += more
                }
            }
            thread.start()
        }
    }
}

struct HostClockNow { func now() -> Double { ProcessInfo.processInfo.systemUptime } }

/// The browser's page as the only screen.
struct TrialScreen: PictureTaking, ElementListing {
    static let screen = ScreenFrame(number: 1, pixelWidth: OwnBrowser.size.width, pixelHeight: OwnBrowser.size.height, frame: CGRect(x: 0, y: 0, width: OwnBrowser.size.width, height: OwnBrowser.size.height))
    let browser: OwnBrowser, title: String

    func pictures(of screen: Int?) async throws -> [HandsPicture] {
        guard let data = browser.whole() else { return [] }
        return [HandsPicture(jpeg: data, label: "The only screen, 1600 x 1000 pixels", screen: Self.screen)]
    }

    private var app: FrontApp { FrontApp(name: "Google Chrome", bundleID: "com.google.Chrome", window: title, frame: Self.screen.frame, pid: 5, windowNumber: 9) }
    private var here: ActionContext { ActionContext(app: app) }
    func begin() async {}
    func read() async throws -> ElementList { ElementList(app: app, elements: []) }
    func inFront() async -> FrontApp? { app }
    func aim(_ command: HandCommand, on screens: [ScreenFrame]) async throws -> Aim {
        switch command {
        case let .click(.pixel(place), _), let .type(_, .pixel(place)?): return Aim(point: CGPoint(x: place.x, y: place.y), context: here)
        case let .drag(.pixel(from), .pixel(to)): return Aim(point: CGPoint(x: from.x, y: from.y), end: CGPoint(x: to.x, y: to.y), context: here)
        case .key, .type(_, nil), .wait, .scroll, .done, .open, .focus, .menu: return Aim(context: here)
        default: throw HandsFailure.notThere
        }
    }
}

struct TrialHands: HandsActing {
    func perform(_ command: HandCommand, aim: Aim, through gate: InputGate) async throws -> HandsEffect {
        if let point = aim.point, case let (isDrag, end) = (aim.end != nil, aim.end ?? point) {
            try gate.post(.move(to: point))
            try gate.post(.buttonDown(.left, at: point))
            if isDrag { try gate.post(.drag(.left, to: end)) }
            try gate.post(.buttonUp(.left, at: end))
        }
        switch command {
        case let .type(text, _):
            for letter in text { try gate.post(letter.isNewline ? .keyDown(KeyChord(.named(.enter))) : .text(String(letter))) }
        case let .key(chord, times): for _ in 0..<times { try gate.post(.keyDown(chord)); try gate.post(.keyUp(chord)) }
        default: break
        }
        return .done
    }
}

/// A short rest after each step, as the app has it.
struct TrialSettling: ScreenSettling {
    func begin() async {}
    func settle(_ moment: SettleMoment) async throws { try await Task.sleep(for: .milliseconds(moment == .endOfTurn ? 300 : 60)) }
    func end() async {}
}

@MainActor
final class TrialStage: HandsStage {
    private(set) var heard = "", reports: [ReflexReport] = []
    func hear(_ text: String) { heard += text }
    func replyEnded() { heard += " | " }
    func approach(_ aim: Aim, for command: HandCommand) async {}
    func confirm(_ question: RiskQuestion) async -> Bool { true }
    func stepFailed(_ failure: HandsFailure) { heard += "[failed: \(failure)] " }
    func reflexEnded(_ report: ReflexReport) { reports.append(report) }
}

@MainActor
final class TrialWatcher: StopWatching {
    func start(_ onStop: @escaping @MainActor (StopReason) -> Void) {}
    func stop() {}
}
