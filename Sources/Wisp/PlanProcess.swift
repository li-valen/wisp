import Foundation
import WispCore

/// One running `claude` command, with lines going in and lines coming out.
///
/// Reads and writes are asynchronous, so a child that stops reading or floods its output cannot block Wisp. All state
/// lives on `queue`. `lines` ends once the command has exited, or can no longer be understood and was stopped.
final class PlanProcess: @unchecked Sendable {
    let lines: AsyncStream<Data>

    private static let maxWaitingLines = 4096
    private static let maxWaitingBytes = 16 * 1024 * 1024
    private static let chunkBytes = 64 * 1024
    /// Output can still be in the pipe when the exit is noticed.
    private static let lastOutputGrace: DispatchTimeInterval = .milliseconds(300)

    private let process = Process()
    private let queue = DispatchQueue(label: "com.valen.wisp.plan-process")
    private let input: DispatchIO
    private let output: DispatchIO
    private let quitGrace: Duration
    private let sink: AsyncStream<Data>.Continuation

    private var buffer = PlanLineBuffer()
    private var waitingBytes = 0
    private var hasExited = false
    private var isStopping = false
    private var exitWaiters: [CheckedContinuation<Void, Never>] = []

    init(setup: PlanSetup, arguments: [String]) throws {
        guard let command = setup.command else { throw PlanError.missingCLI }
        do {
            try setup.createFolders()
        } catch {
            throw PlanError.other("Wisp could not create its folder for Claude Code. \(error.localizedDescription)")
        }

        let inputPipe = Pipe()
        let outputPipe = Pipe()
        process.executableURL = command
        process.arguments = arguments
        process.environment = setup.environment()
        process.currentDirectoryURL = setup.workDirectory
        process.standardInput = inputPipe
        process.standardOutput = outputPipe
        // Never read, so it can never fill up, and nothing in it can end up in a log.
        process.standardError = FileHandle.nullDevice

        quitGrace = setup.limits.quit
        (lines, sink) = AsyncStream.makeStream(bufferingPolicy: .bufferingOldest(Self.maxWaitingLines))
        input = Self.channel(inputPipe.fileHandleForWriting, on: queue)
        output = Self.channel(outputPipe.fileHandleForReading, on: queue)

        process.terminationHandler = { [weak self] _ in
            guard let self else { return }
            self.queue.async { self.noteExit() }
        }
        do {
            try process.run()
        } catch {
            input.close(flags: .stop)
            output.close(flags: .stop)
            throw PlanError.other("Claude Code could not be started. \(error.localizedDescription)")
        }
        output.setLimit(lowWater: 1)
        output.setLimit(highWater: Self.chunkBytes)
        output.read(offset: 0, length: .max, queue: queue) { [weak self] isDone, data, _ in
            self?.receive(data, isDone: isDone)
        }
    }

    deinit {
        Self.end(process, input: input, grace: quitGrace)
    }

    /// Queues a line. A failed write means the command is gone, which `lines` ending reports.
    func send(_ line: Data) {
        let data = line.withUnsafeBytes { DispatchData(bytes: $0) }
        input.write(offset: 0, data: data, queue: queue) { _, _, _ in }
    }

    /// Call for each line taken from `lines`. Unread lines count against a limit, so output nobody reads cannot pile up.
    func noteRead(_ line: Data) {
        queue.async { [self] in waitingBytes -= line.count }
    }

    /// Asks the command to quit, then forces it. Safe to call more than once.
    func stop() {
        queue.async { [self] in
            guard !isStopping, !hasExited else { return }
            isStopping = true
            Self.end(process, input: input, grace: quitGrace)
        }
    }

    func waitForExit() async {
        await withCheckedContinuation { waiter in
            queue.async { [self] in
                guard !hasExited else { return waiter.resume() }
                exitWaiters.append(waiter)
            }
        }
    }

    // MARK: - On the queue

    private func receive(_ data: DispatchData?, isDone: Bool) {
        if let data, !data.isEmpty { split(Data(data)) }
        if isDone { sink.finish() }
    }

    private func split(_ chunk: Data) {
        do {
            let (rest, complete) = try buffer.appending(chunk)
            buffer = rest
            for line in complete {
                waitingBytes += line.count
                guard waitingBytes <= Self.maxWaitingBytes else { return giveUp() }
                if case .dropped = sink.yield(line) { return giveUp() }
            }
        } catch {
            giveUp()
        }
    }

    /// The output is no longer usable. Ending `lines` tells the reader.
    private func giveUp() {
        sink.finish()
        stop()
    }

    private func noteExit() {
        hasExited = true
        input.close(flags: .stop)
        exitWaiters.forEach { $0.resume() }
        exitWaiters = []
        // Normally the end of the output does this first. A leftover grandchild could hold the pipe open.
        queue.asyncAfter(deadline: .now() + Self.lastOutputGrace) { [self] in
            sink.finish()
            output.close(flags: .stop)
        }
    }

    // MARK: - Helpers

    /// Static, so it also works while the object is going away. Foundation collects the exit status, so no zombie stays.
    private static func end(_ process: Process, input: DispatchIO, grace: Duration) {
        input.close(flags: .stop)
        guard process.isRunning else { return }
        process.terminate()
        let parts = grace.components
        let seconds = Double(parts.seconds) + Double(parts.attoseconds) / 1e18
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds) {
            guard process.isRunning else { return }
            kill(process.processIdentifier, SIGKILL)
        }
    }

    /// The channel keeps the handle, and so the file descriptor, open until it is closed.
    private static func channel(_ handle: FileHandle, on queue: DispatchQueue) -> DispatchIO {
        // Writing to a command that has quit must fail with an error instead of a signal that would end Wisp.
        _ = fcntl(handle.fileDescriptor, F_SETNOSIGPIPE, 1)
        return DispatchIO(type: .stream, fileDescriptor: handle.fileDescriptor, queue: queue) { _ in
            try? handle.close()
        }
    }
}
