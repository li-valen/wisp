import CoreGraphics
import Foundation

/// What LiveScreen knows: who holds the feed, which displays there are, the newest frame of each, and who waits for what. It
/// neither captures nor knows how that is done.
///
/// From the first hold to the last one is a run, and each has a number. Whoever fills the store says for which run, so that
/// what a stream still sends after its end gets lost instead of turning up later.
public final class FrameStore: @unchecked Sendable {
    private enum State {
        case off
        case on(run: Int)
        /// It ended although it is being held, and stays that way until the next hold.
        case ended(LiveFeedError)
    }

    private struct Watched {
        /// A new one each time the display comes, so that a reader does not slip from one stay into the next.
        let number: Int
        let display: LiveDisplay
        let newest: LiveFrame?
        let hasShown: Bool

        func showing(_ frame: LiveFrame) -> Watched {
            Watched(number: number, display: display, newest: frame, hasShown: true)
        }

        func changed(to display: LiveDisplay) -> Watched {
            Watched(number: number, display: display, newest: nil, hasShown: hasShown)
        }
    }

    private enum Need {
        /// The start is over.
        case start
        case seen(CGDirectDisplayID, after: ContinuousClock.Instant)
        case newer(watched: Int, than: Int)
    }

    /// Nil only for `.start`, and for a reader whose display is gone.
    private typealias Answer = Result<LiveFrame?, Error>

    private struct Waiter {
        let number: Int
        let need: Need
        let continuation: CheckedContinuation<LiveFrame?, Error>
        let helper: Task<Void, Never>?

        /// Not with the lock: what waited goes on at once.
        func finish(with answer: Answer) {
            helper?.cancel()
            continuation.resume(with: answer)
        }
    }

    /// Guards everything below.
    private let lock = NSLock()
    private var state = State.off
    private var holds: Set<FeedHold> = []
    /// Nil until the displays of this run have been looked up.
    private var watched: [Watched]?
    private var waiters: [Waiter] = []
    private var startEnds: ContinuousClock.Instant?
    private var isStartOver = false
    private var startProblem: LiveFeedError?
    private var lastNumber = 0

    public init() {}

    // MARK: - Holds

    /// One more hold. The first one begins a run, and so does the first one after the feed ended by itself.
    public func take(at now: ContinuousClock.Instant) -> (hold: FeedHold, run: Int) {
        lock.withLock {
            let hold = FeedHold(number: nextNumber())
            holds.insert(hold)
            if case let .on(run) = state { return (hold, run) }
            let run = nextNumber()
            state = .on(run: run)
            (startEnds, isStartOver, startProblem) = (now + WatchTiming.start, false, nil)
            return (hold, run)
        }
    }

    /// More than once does no harm. After the last one there are no frames, and every reader and everyone waiting is done.
    public func drop(_ hold: FeedHold) {
        change {
            guard holds.remove(hold) != nil, holds.isEmpty, case .on = state else { return }
            state = .off
            watched = nil
        }
    }

    /// The run that is to be captured now, or nil when nothing is.
    public var run: Int? {
        lock.withLock { currentRun }
    }

    // MARK: - Reading

    /// Those that have had a frame, in the order in which they were given.
    public var displays: [LiveDisplay] {
        lock.withLock { (watched ?? []).filter(\.hasShown).map(\.display) }
    }

    /// See `LiveFeed`.
    public func allDisplays() throws -> [LiveDisplay] {
        try lock.withLock {
            if let problem { throw problem }
            return (watched ?? []).map(\.display)
        }
    }

    public func newest(of display: CGDirectDisplayID) -> LiveFrame? {
        lock.withLock { find(display)?.newest }
    }

    /// Nil when there is none yet that is known to be true at that moment.
    public func frame(of display: CGDirectDisplayID, seenAfter moment: ContinuousClock.Instant) throws -> LiveFrame? {
        try lock.withLock { answer(to: .seen(display, after: moment)) }?.get()
    }

    /// Waits for such a frame. `helper` may see to it that one comes: it runs alongside, is cancelled once there is one, and
    /// its error ends the wait.
    public func nextFrame(
        of display: CGDirectDisplayID, seenAfter moment: ContinuousClock.Instant,
        helper: @escaping @Sendable () async throws -> Void
    ) async throws -> LiveFrame {
        guard let frame = try await wait(for: .seen(display, after: moment), helper: helper) else {
            throw LiveFeedError.noSuchDisplay
        }
        return frame
    }

    /// See `LiveFrames.arrivals`. A picture is fetched when the reader asks for it, so a slow one holds up no old frames.
    public func arrivals(of display: CGDirectDisplayID) -> AsyncStream<LiveFrame> {
        guard let watched = lock.withLock({ find(display)?.number }) else { return AsyncStream { $0.finish() } }
        let reader = Reader(watched: watched)
        return AsyncStream { [self] in
            // It can only fail because the reader was cancelled, and then its stream has to end as well.
            guard let frame = try? await wait(for: .newer(watched: reader.watched, than: reader.lastSerial)) else { return nil }
            reader.lastSerial = frame.serial
            return frame
        }
    }

    /// How many are waiting. For tests.
    public var waitingCount: Int { lock.withLock { waiters.count } }

    // MARK: - The start

    /// Returns once every display has a frame, or with those that have one when the time for it is up. If none has, it throws.
    /// A run has only one start: later on this returns at once.
    public func started(clock: any WatchClock) async throws {
        let (run, end) = lock.withLock { (currentRun, startEnds ?? clock.now) }
        _ = try await wait(for: .start) { [self] in
            try await clock.sleep(until: end)
            if let run { endStart(run: run) }
        }
    }

    /// No more frames are to be waited for. The reason counts if there are none at all.
    public func endStart(because problem: LiveFeedError? = nil, run: Int) {
        change {
            guard currentRun == run, !isStartOver else { return }
            (isStartOver, startProblem) = (true, problem)
        }
    }

    // MARK: - Filling

    /// The displays there are now, the main one first. The others are gone. One whose size or place is new needs a new frame.
    public func watch(_ displays: [LiveDisplay], run: Int) {
        change {
            guard currentRun == run else { return }
            watched = displays.map { display in
                guard let old = find(display.id) else {
                    return Watched(number: nextNumber(), display: display, newest: nil, hasShown: false)
                }
                return old.display == display ? old : old.changed(to: display)
            }
        }
    }

    /// A new picture. Dropped if it was captured before the newest one, or if the display is no longer like that.
    public func add(
        _ picture: any FramePicture, gray: GrayImage, of display: LiveDisplay, at capturedAt: ContinuousClock.Instant, run: Int
    ) {
        update(display, run: run) { newest in
            if let newest, capturedAt < newest.capturedAt { return nil }
            return LiveFrame(display: display, serial: nextNumber(), capturedAt: capturedAt, gray: gray, picture: picture)
        }
    }

    /// The display still looked like its newest frame at that moment. With `serial` only if that is the newest one.
    public func seen(_ display: LiveDisplay, at moment: ContinuousClock.Instant, serial: Int? = nil, run: Int) {
        update(display, run: run) { newest in
            guard let newest, serial == nil || serial == newest.serial else { return nil }
            return newest.seen(at: moment)
        }
    }

    /// The feed is over, although it may still be held.
    public func end(_ error: LiveFeedError, run: Int) {
        change {
            guard currentRun == run else { return }
            state = .ended(error)
            watched = nil
        }
    }

    private func update(_ display: LiveDisplay, run: Int, _ next: (LiveFrame?) -> LiveFrame?) {
        change {
            guard currentRun == run, let index = watched?.firstIndex(where: { $0.display == display }),
                  let old = watched?[index], let frame = next(old.newest) else { return }
            watched?[index] = old.showing(frame)
        }
    }

    // MARK: - Waiting

    /// Changes something and answers everyone who has been waiting for it.
    private func change(_ body: () -> Void) {
        let answered: [(Waiter, Answer)] = lock.withLock {
            body()
            guard !waiters.isEmpty else { return [] }
            let answered = waiters.compactMap { waiter in answer(to: waiter.need).map { (waiter, $0) } }
            let numbers = Set(answered.map(\.0.number))
            waiters.removeAll { numbers.contains($0.number) }
            return answered
        }
        answered.forEach { $0.finish(with: $1) }
    }

    private func wait(for need: Need, helper: (@Sendable () async throws -> Void)? = nil) async throws -> LiveFrame? {
        let number = lock.withLock { nextNumber() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let known: Answer? = lock.withLock {
                    if Task.isCancelled { return .failure(CancellationError()) }
                    if let answer = answer(to: need) { return answer }
                    let help = helper.map { helper in
                        Task { do { try await helper() } catch { self.fail(number, with: error) } }
                    }
                    waiters.append(Waiter(number: number, need: need, continuation: continuation, helper: help))
                    return nil
                }
                if let known { continuation.resume(with: known) }
            }
        } onCancel: {
            fail(number, with: CancellationError())
        }
    }

    /// Does nothing if the wait is over.
    private func fail(_ number: Int, with error: Error) {
        let waiter: Waiter? = lock.withLock {
            guard let index = waiters.firstIndex(where: { $0.number == number }) else { return nil }
            return waiters.remove(at: index)
        }
        waiter?.finish(with: .failure(error))
    }

    // MARK: - Only with the lock

    /// Nil as long as there is something to wait for.
    private func answer(to need: Need) -> Answer? {
        switch need {
        case .start: return startAnswer
        case let .seen(display, moment):
            if let problem { return .failure(problem) }
            guard let watched = find(display) else { return .failure(LiveFeedError.noSuchDisplay) }
            guard let frame = watched.newest, frame.seenAt >= moment else { return nil }
            return .success(frame)
        case let .newer(number, serial):
            guard let watched = watched?.first(where: { $0.number == number }) else { return .success(nil) }
            guard let frame = watched.newest, frame.serial > serial else { return nil }
            return .success(frame)
        }
    }

    private var startAnswer: Answer? {
        if currentRun == nil { return .failure(problem ?? .off) }
        let all = watched ?? []
        let ready = all.filter(\.hasShown)
        if !ready.isEmpty, isStartOver || ready.count == all.count { return .success(nil) }
        guard isStartOver else { return nil }
        return .failure(startProblem ?? .failed("no picture came in time"))
    }

    private var problem: LiveFeedError? {
        switch state {
        case .off: .off
        case let .ended(error): error
        case .on: watched == nil ? .off : nil  // no hold has been given out yet
        }
    }

    private var currentRun: Int? {
        if case let .on(run) = state { run } else { nil }
    }

    private func find(_ display: CGDirectDisplayID) -> Watched? {
        watched?.first { $0.display.id == display }
    }

    private func nextNumber() -> Int {
        lastNumber += 1
        return lastNumber
    }
}

private extension FrameStore {
    /// How far one reader has got. Only touched while it asks for its next picture, and it cannot ask twice at a time.
    final class Reader: @unchecked Sendable {
        let watched: Int
        var lastSerial = 0

        init(watched: Int) {
            self.watched = watched
        }
    }
}
