import Darwin
import Foundation
import os
import ReflexCore

/// A chess engine as a process of its own, asked over its input and output. It gets little of the Mac, has a limit for each answer, and may go away at any moment: then
/// there is no answer, and nothing else happens.
final class UCIEngine: GameEngine, @unchecked Sendable {  // everything mutable is guarded by `condition`
    private static let log = Logger(subsystem: "com.valen.wisp", category: "engine")
    private static let start = 5.0, late = 1.5, threads = 2, memory = 64, longestLine = 8_192

    private let process = Process(), input = Pipe(), output = Pipe()
    private let condition = NSCondition()
    private var lines: [String] = [], rest = Data(), isGone = false
    private var options: Set<String> = []

    /// Nil if it does not start or does not speak UCI.
    init?(_ program: URL) {
        (process.executableURL, process.arguments, process.environment) = (program, [], ["PATH": "/usr/bin:/bin"])
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        (process.standardInput, process.standardOutput, process.standardError) = (input, output, FileHandle.nullDevice)
        process.qualityOfService = .utility
        // Writing to a program that has just ended would end Wisp as well.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        output.fileHandleForReading.readabilityHandler = { [weak self] in self?.hear($0.availableData) }
        do { try process.run() } catch {
            Self.log.error("The engine did not start: \((error as NSError).code)")
            output.fileHandleForReading.readabilityHandler = nil
            return nil
        }
        setpriority(PRIO_PROCESS, id_t(process.processIdentifier), 10)
        say(["uci"])
        guard waits(for: Self.start, until: { [self] line in
            if line.hasPrefix("option name "), let name = line.dropFirst(12).components(separatedBy: " type ").first { options.insert(name) }
            return line == "uciok"
        }) else {
            Self.log.error("The engine did not say uciok. Gone: \(self.condition.withLock { self.isGone })")
            end()
            return nil
        }
        if options.contains("Threads") { say(["setoption name Threads value \(Self.threads)"]) }
        if options.contains("Hash") { say(["setoption name Hash value \(Self.memory)"]) }
    }

    deinit { end() }

    // MARK: - GameEngine

    func answer(_ question: EngineQuestion, unless isOver: @escaping () -> Bool) -> EngineAnswer? {
        say(["isready"])
        guard waits(for: Self.start, unless: isOver, until: { $0 == "readyok" }) else {
            Self.log.error("The engine was not ready. Gone: \(self.condition.withLock { self.isGone })")
            return nil
        }
        say(UCITalk.question(question, options: options))
        var talk = UCITalk(), answer: EngineAnswer?
        let isThrough = { (line: String) -> Bool in
            answer = talk.take(line)
            return line.hasPrefix("bestmove")
        }
        if !waits(for: question.seconds + Self.late, unless: isOver, until: isThrough) {
            say(["stop"])
            // What it has found by then is still good.
            guard !isOver(), waits(for: 0.3, until: isThrough) else {
                Self.log.error("The engine did not answer. Gone: \(self.condition.withLock { self.isGone })")
                return nil
            }
        }
        return answer
    }

    func end() {
        output.fileHandleForReading.readabilityHandler = nil
        guard process.isRunning else { return }
        say(["stop", "quit"])
        if !hasEnded(within: 0.2) { process.terminate() }
        if !hasEnded(within: 0.3) { kill(process.processIdentifier, SIGKILL) }
    }

    var identifier: Int32 { process.processIdentifier }

    private func hasEnded(within seconds: Double) -> Bool {
        let limit = Date(timeIntervalSinceNow: seconds)
        while process.isRunning, Date() < limit { usleep(5_000) }
        return !process.isRunning
    }

    // MARK: - Talking

    private func say(_ all: [String]) {
        do { try input.fileHandleForWriting.write(contentsOf: Data((all.joined(separator: "\n") + "\n").utf8)) } catch { condition.withLock { isGone = true } }
    }

    private func hear(_ data: Data) {
        condition.withLock {
            if data.isEmpty {
                isGone = true
                output.fileHandleForReading.readabilityHandler = nil
            }
            rest += data
            while let end = rest.firstIndex(of: 10) {
                lines.append(String(decoding: rest[rest.startIndex..<end].prefix(Self.longestLine), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
                rest = Data(rest[rest.index(after: end)...])
            }
            // Something that never ends its line, or talks without being asked.
            if rest.count > Self.longestLine * 8 { rest = Data() }
            if lines.count > 5_000 { lines.removeFirst(lines.count - 5_000) }
            condition.broadcast()
        }
    }

    /// False if that line did not come by then, or the program is gone.
    private func waits(for seconds: Double, unless isOver: () -> Bool = { false }, until isIt: (String) -> Bool) -> Bool {
        let limit = Date(timeIntervalSinceNow: seconds)
        while true {
            let (new, gone) = condition.withLock { () -> ([String], Bool) in
                if lines.isEmpty, !isGone { condition.wait(until: min(limit, Date(timeIntervalSinceNow: 0.02))) }
                defer { lines = [] }
                return (lines, isGone)
            }
            if new.contains(where: isIt) { return true }
            if gone && new.isEmpty || isOver() || Date() >= limit { return false }
        }
    }
}
