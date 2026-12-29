import Foundation

/// Second eyes with a thread of their own: whoever asks goes on meanwhile. If several ask while it is busy, one answer is for all of them.
public final class AskedAgain: SecondEyes, @unchecked Sendable {  // everything mutable is guarded by `condition`
    private let condition = NSCondition()
    private let look: @Sendable () -> [SeenWords]?
    private let clock: any ReflexClock
    private var asked = 0, askedAt = 0.0, answered = 0, isClosed = false
    private var sight = SecondSight(words: nil, seconds: 0)

    /// - Parameter look: Blocks. Nil if there is nothing that it can say.
    public init(clock: any ReflexClock, _ look: @escaping @Sendable () -> [SeenWords]?) {
        (self.clock, self.look) = (clock, look)
        let thread = Thread { [weak self] in while let self, self.answerNext() {} }
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    /// The thread ends, and nobody gets an answer any more.
    public func close() {
        condition.withLock {
            isClosed = true
            condition.broadcast()
        }
    }

    public func ask() -> Int {
        condition.withLock {
            if asked == answered { askedAt = clock.now() }
            asked += 1
            condition.broadcast()
            return asked
        }
    }

    public func answer(to ticket: Int, until moment: Double) -> SecondSight? {
        condition.withLock {
            while answered < ticket, !isClosed {
                let left = moment - clock.now()
                guard left > 0, condition.wait(until: Date(timeIntervalSinceNow: left)) else { break }
            }
            return answered >= ticket ? sight : nil
        }
    }

    private func answerNext() -> Bool {
        condition.lock()
        // Looks now and then whether anybody still holds on to it.
        while asked == answered, !isClosed { if !condition.wait(until: Date(timeIntervalSinceNow: 0.2)) { break } }
        let (ticket, begin, isOver, isDue) = (asked, askedAt, isClosed, asked > answered)
        condition.unlock()
        if isOver { return false }
        guard isDue else { return true }
        let words = look()
        condition.withLock {
            (answered, sight) = (ticket, SecondSight(words: words, seconds: clock.now() - begin))
            if asked > answered { askedAt = clock.now() }
            condition.broadcast()
        }
        return true
    }
}
