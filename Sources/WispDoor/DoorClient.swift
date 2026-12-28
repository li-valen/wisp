import Foundation

/// What `Wisp --mcp` needs of the running Wisp.
public protocol DoorCalling: Sendable {
    /// - Parameter done: Called once, on any thread.
    /// - Returns: The number of the call, for `letGo`.
    @discardableResult
    func call(_ wish: DoorWish, by sender: DoorSender, patience: Double?, _ done: @escaping @Sendable (DoorAnswer) -> Void) -> Int
    /// Nobody waits for that any more, and `done` is not called. What Wisp does for it ends, if nobody else waits for that.
    func letGo(_ call: Int)
}

/// The other side of the door. It knocks with the first call, and again after Wisp was started anew, so Claude Code does not have to be.
public final class DoorClient: DoorCalling, @unchecked Sendable {  // everything that changes is only touched on `queue`
    private struct Waiting {
        let sender: DoorSender
        let done: @Sendable (DoorAnswer) -> Void
    }

    private let address: DoorAddress
    private let queue = DispatchQueue(label: "wisp.door.client")
    /// Of its own, because whoever gets an answer may just be waiting for `queue`.
    private let answers = DispatchQueue(label: "wisp.door.answers")
    private var channel: DoorChannel?
    private var count = 0
    private var waiting: [Int: Waiting] = [:]

    public init(at address: DoorAddress) { self.address = address }

    @discardableResult
    public func call(_ wish: DoorWish, by sender: DoorSender, patience: Double?, _ done: @escaping @Sendable (DoorAnswer) -> Void) -> Int {
        queue.sync {
            count += 1
            let call = DoorCall(id: count, wish: wish, sender: sender, patience: patience)
            do {
                let line = try JSONEncoder().encode(call)
                guard line.count <= DoorChannel.longestCall else { throw DoorProblem.system("That is too long.") }
                let channel = try openChannel()
                waiting[call.id] = Waiting(sender: sender, done: done)
                channel.send(line)
            } catch {
                tell(done, Self.failed(call.id, error))
            }
            return call.id
        }
    }

    public func letGo(_ call: Int) {
        queue.async { [self] in
            guard let gone = waiting.removeValue(forKey: call), let channel else { return }
            count += 1
            do { channel.send(try JSONEncoder().encode(DoorCall(id: count, wish: .letGo(call), sender: gone.sender))) } catch { channel.close() }
        }
    }

    // MARK: - On the queue

    private func openChannel() throws -> DoorChannel {
        if let channel { return channel }
        let me = Opened()
        let next = DoorChannel(try address.connect(), on: queue, longest: DoorChannel.longestAnswer) { [weak self] in
            self?.take($0)
        } onEnd: { [weak self] in self?.ended(me.channel) }
        me.channel = next
        channel = next
        next.open()
        return next
    }

    private func take(_ line: Data) {
        do {
            let answer = try JSONDecoder().decode(DoorAnswer.self, from: line)
            if let done = waiting.removeValue(forKey: answer.call)?.done { tell(done, answer) }
        } catch { channel?.close() }  // which tells everybody who waits
    }

    private func ended(_ old: DoorChannel?) {
        guard old === channel else { return }
        channel = nil
        let left = waiting
        waiting = [:]
        for (call, one) in left { tell(one.done, Self.failed(call, DoorProblem.lost)) }
    }

    private func tell(_ done: @escaping @Sendable (DoorAnswer) -> Void, _ answer: DoorAnswer) { answers.async { done(answer) } }

    private static func failed(_ call: Int, _ error: any Error) -> DoorAnswer {
        DoorAnswer(call: call, parts: [.text(error.localizedDescription)], hasFailed: true)
    }

    private final class Opened: @unchecked Sendable { weak var channel: DoorChannel? }
}
