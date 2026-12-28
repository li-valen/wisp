import Foundation

/// `Wisp --mcp` and `Wisp --do "..."`: the program without its app. It opens no window and asks for no permission, and only talks to the Wisp that
/// is running.
public enum DoorCommand: Equatable, Sendable {
    case mcp
    case ask(String)
    /// `--do` without anything to do.
    case usage

    private static let badUse: Int32 = 64  // EX_USAGE in sysexits.h

    /// Nil starts the app as ever.
    public init?(_ arguments: [String]) {
        switch arguments.dropFirst().first {
        case "--mcp": self = .mcp
        case "--do":
            // Also without quotes around it.
            let words = arguments.dropFirst(2).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            self = words.isEmpty ? .usage : .ask(words)
        default: return nil
        }
    }

    /// Returns once it is over, with what the program ends with. Ending it earlier stops what Wisp does for it.
    public func run(version: String) -> Int32 {
        switch self {
        case .mcp: return Self.serve(version: version)
        case let .ask(words): return Self.ask(words)
        case .usage:
            Self.write("Say what Wisp should do: Wisp --do \"open Notes and write a list with milk and eggs\"", to: .standardError)
            return Self.badUse
        }
    }

    private static func serve(version: String) -> Int32 {
        let output = NSLock()
        let session = McpSession(version: version, door: DoorClient(at: .current())) { line in
            output.withLock { write(line + [UInt8(ascii: "\n")], to: .standardOutput) }
        }
        var lines = DoorLines(longest: DoorChannel.longestCall)
        while let chunk = input() {
            do { try lines.take(chunk).forEach(session.take) } catch {
                write("wisp: a line was too long.", to: .standardError)
                return EXIT_FAILURE
            }
        }
        return EXIT_SUCCESS
    }

    /// Waits for more. Nil once the other program has closed it.
    private static func input() -> Data? {
        var room = [UInt8](repeating: 0, count: 1 << 16)
        while true {
            let count = read(STDIN_FILENO, &room, room.count)
            if count > 0 { return Data(room[..<count]) }
            if count == 0 || errno != EINTR { return nil }
        }
    }

    private static func ask(_ words: String) -> Int32 {
        let end = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var isDone = false  // read only after `end`
        let door = DoorClient(at: .current())
        door.call(.ask(words), by: DoorSender(name: "Terminal"), patience: nil) { answer in
            // The steps behind it are for programs. If it did not work, they say how far it got.
            if answer.hasFailed { write(answer.text, to: .standardError) } else { write(answer.firstText, to: .standardOutput) }
            isDone = !answer.hasFailed
            end.signal()
        }
        return withExtendedLifetime(door) {
            end.wait()
            return isDone ? EXIT_SUCCESS : EXIT_FAILURE
        }
    }

    private static func write(_ words: String, to output: FileHandle) { write(Data((words + "\n").utf8), to: output) }

    /// Nobody can be told if this does not work, because whoever reads it has gone.
    private static func write(_ data: Data, to output: FileHandle) { try? output.write(contentsOf: data) }
}
