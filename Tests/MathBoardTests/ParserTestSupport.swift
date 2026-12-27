import WispCanvas
import XCTest

extension XCTestCase {
    func pieces(_ text: String) -> [ReplyPiece] {
        var splitter = ReplySplitter()
        return splitter.feed(text) + splitter.finish()
    }

    /// The command of a single line, or nil when it is dropped.
    func draw(_ line: String) -> DrawCommand? {
        guard case let .draw(command)? = pieces(line).first else { return nil }
        return command
    }

    /// The same for a line of math.
    func math(_ line: String) -> MathCommand? {
        guard case let .math(command)? = pieces(line).first else { return nil }
        return command
    }

    func maths(_ lines: [String]) -> [MathCommand] {
        pieces(lines.joined(separator: "\n")).compactMap { piece in
            guard case let .math(command) = piece else { return nil }
            return command
        }
    }

    /// The board that a stream leaves behind, through the real parser.
    func live(_ stream: String) -> LiveBoard { pieces(stream).reduce(LiveBoard()) { $0.applying($1) } }

    func draws(_ lines: [String]) -> [DrawCommand] {
        pieces(lines.joined(separator: "\n")).compactMap { piece in
            guard case let .draw(command) = piece else { return nil }
            return command
        }
    }

    func scalars(_ command: DrawCommand?) -> [[Unicode.Scalar]] {
        guard case let .item(text)? = command else { return [] }
        return [Array(text.unicodeScalars)]
    }

    func text(_ scalars: ArraySlice<Unicode.Scalar>) -> String {
        String(String.UnicodeScalarView(scalars))
    }

    /// Feeds the chunks and joins neighbouring speech, whose cuts depend on the chunks. Compares speech by scalar.
    func joined(_ chunks: [String]) -> [JoinedReply] {
        var splitter = ReplySplitter()
        let all = chunks.flatMap { splitter.feed($0) } + splitter.finish()
        return all.reduce(into: []) { result, piece in
            switch piece {
            case let .draw(command):
                result.append(.draw(command))
            case let .math(command):
                result.append(.math(command))
            case let .speech(text):
                XCTAssertFalse(text.isEmpty)
                guard case let .speech(before)? = result.last else { return result.append(.speech(Array(text.utf8))) }
                result[result.count - 1] = .speech(before + text.utf8)
            }
        }
    }

    func spoken(_ pieces: [JoinedReply]) -> [UInt8] {
        pieces.flatMap { piece -> [UInt8] in
            guard case let .speech(bytes) = piece else { return [] }
            return bytes
        }
    }

    /// The input without its draw lines, worked out the slow way.
    func expectedSpeech(_ text: String) -> [UInt8] {
        let lines = Array(text.utf8).split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false)
        let isDraw = lines.map { $0.first { ![9, 13, 32].contains($0) } == UInt8(ascii: "@") }
        return lines.indices.filter { !isDraw[$0] }.flatMap { index in
            Array(lines[index]) + (index < lines.count - 1 ? [UInt8(ascii: "\n")] : [])
        }
    }
}

enum JoinedReply: Equatable {
    case speech([UInt8])
    case draw(DrawCommand)
    case math(MathCommand)

    var isDraw: Bool {
        if case .speech = self { false } else { true }
    }
}

struct ParserTestRandom: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state ^ (state >> 29)
    }
}
