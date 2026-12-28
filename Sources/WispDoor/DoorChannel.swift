import Foundation

/// Cuts what arrives into lines. What is too long is no line of anybody who belongs here.
struct DoorLines {
    struct TooLong: Error {}

    private static let end = UInt8(ascii: "\n")
    let longest: Int
    private var begun = Data()

    init(longest: Int) { self.longest = longest }

    mutating func take(_ chunk: Data) throws -> [Data] {
        let pieces = chunk.split(separator: Self.end, omittingEmptySubsequences: false)
        var whole: [Data] = []
        for (index, piece) in pieces.enumerated() {
            guard begun.count + piece.count <= longest else { throw TooLong() }
            begun.append(piece)
            guard index < pieces.count - 1 else { break }
            if !begun.isEmpty { whole.append(begun) }
            begun = Data()
        }
        return whole
    }
}

/// One open connection: whole lines in both directions. Neither side can hold up the other, because nothing in here waits.
public final class DoorChannel: @unchecked Sendable {  // everything that changes is only touched on `queue`
    /// Wisp only takes short calls. What it sends back holds pictures.
    static let longestCall = 1 << 20, longestAnswer = 64 << 20
    /// What somebody who does not read may leave lying there.
    private static let mostWaiting = 128 << 20

    private let queue: DispatchQueue
    private let io: DispatchIO
    private var lines: DoorLines
    private var waiting = 0
    private var isClosing = false, isOver = false
    private let onLine: @Sendable (Data) -> Void, onEnd: @Sendable () -> Void

    /// Owns the socket from here on. Both functions are called on `queue`, and `onEnd` once.
    init(
        _ socket: Int32, on queue: DispatchQueue, longest: Int, onLine: @escaping @Sendable (Data) -> Void, onEnd: @escaping @Sendable () -> Void
    ) {
        (self.queue, self.onLine, self.onEnd) = (queue, onLine, onEnd)
        lines = DoorLines(longest: longest)
        io = DispatchIO(type: .stream, fileDescriptor: socket, queue: queue) { _ in Darwin.close(socket) }
        io.setLimit(lowWater: 1)
    }

    deinit { io.close(flags: .stop) }

    /// Call it once the owner knows this one, because the first line can be there at once.
    func open() {
        io.read(offset: 0, length: .max, queue: queue) { [weak self] isDone, data, _ in
            guard let self, !isOver else { return }
            if let data, !data.isEmpty { take(Data(data)) }
            if isDone { end() }
        }
    }

    /// Adds the line break. Without anybody on the other side it is lost, and `onEnd` says so.
    func send(_ line: Data) {
        queue.async { [self] in
            guard !isOver, !isClosing else { return }
            waiting += line.count
            guard waiting <= Self.mostWaiting else { return end() }
            let whole = (line + [UInt8(ascii: "\n")]).withUnsafeBytes { DispatchData(bytes: $0) }
            io.write(offset: 0, data: whole, queue: queue) { [weak self] isDone, _, error in
                guard let self, isDone else { return }
                waiting -= line.count
                if error != 0 || isClosing && waiting == 0 { end() }
            }
        }
    }

    /// What was sent before still gets there. Then `onEnd` is called.
    func close() {
        queue.async { [self] in
            isClosing = true
            if waiting == 0 { end() }
        }
    }

    private func take(_ chunk: Data) {
        do {
            for line in try lines.take(chunk) where !isOver && !isClosing { onLine(line) }
        } catch { end() }
    }

    private func end() {
        guard !isOver else { return }
        isOver = true
        io.close(flags: .stop)
        onEnd()
    }
}
