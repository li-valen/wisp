import CoreGraphics
import LiveWatchCore

/// Keeps a stream going for every display, from the first hold to the last one.
///
/// Whatever goes wrong is mended in one way: look the displays up again, let go of the streams that no longer fit, and start
/// the ones that are missing. That happens at most once in `pace`.
actor StreamRun {
    static let pace: Duration = .seconds(1)

    private struct Running {
        let number: Int
        let source: any DisplaySource
        let stream: any DisplayStreaming
        /// Whether `start` is through. Before that it cannot be stopped.
        let isUp: Bool

        func with(source: (any DisplaySource)? = nil, isUp: Bool? = nil) -> Running {
            Running(number: number, source: source ?? self.source, stream: stream, isUp: isUp ?? self.isUp)
        }
    }

    /// The store's number for this run.
    nonisolated let number: Int
    private let screens: any ScreenFinding
    private let store: FrameStore
    private let clock: any WatchClock
    /// Wakes `keepUp` to see whether a search is wanted.
    private let (calls, call): (AsyncStream<Void>, AsyncStream<Void>.Continuation)

    private var isOver = false
    private var work: [Task<Void, Never>] = []
    /// What was found last, also without a stream.
    private var sources: [any DisplaySource] = []
    private var running: [CGDirectDisplayID: Running] = [:]
    private var lastStream = 0
    private var isSearchWanted = false
    private var needsNewStreams = false

    init(number: Int, screens: any ScreenFinding, store: FrameStore, clock: any WatchClock) {
        self.number = number
        self.screens = screens
        self.store = store
        self.clock = clock
        (calls, call) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    }

    // MARK: - Begin and end

    func begin() {
        guard !isOver, work.isEmpty else { return }
        let changes = screens.changes()
        work = [Task { await keepUp() }, Task { await listen(to: changes) }]
    }

    /// Nothing is captured any more when this returns. The one exception is a stream that is still starting: it is stopped the
    /// moment it runs, because macOS may take any time over it.
    func end() async {
        guard !isOver else { return }
        isOver = true
        work.forEach { $0.cancel() }
        let streams = running.values.filter(\.isUp).map(\.stream)
        (running, sources) = ([:], [])
        await withTaskGroup(of: Void.self) { group in
            for stream in streams { group.addTask { await stream.stop() } }
        }
    }

    private func keepUp() async {
        var calls = calls.makeAsyncIterator()
        while !isOver {
            let began = clock.now
            isSearchWanted = false
            if await !lookUp() { isSearchWanted = true }
            // A call may be left over from something that this search has already seen.
            while !isSearchWanted { guard await calls.next() != nil else { return } }
            // Whatever else happens until then is seen by the next search as well. Fails only when this is over.
            do { try await clock.sleep(until: began + Self.pace) } catch { return }
        }
    }

    private func searchAgain() {
        isSearchWanted = true
        call.yield()
    }

    private func listen(to changes: AsyncStream<ScreensChange>) async {
        for await change in changes {
            if change == .woke { needsNewStreams = true }
            searchAgain()
        }
    }

    // MARK: - The displays

    /// Returns false if it has to be done again without another reason.
    private func lookUp() async -> Bool {
        guard screens.isAllowed else {
            await giveUp(because: .notAllowed)
            return true
        }
        let found: [any DisplaySource]
        do { found = try await screens.find() } catch {
            await cope(with: LiveFeedError(capturing: error))
            return false
        }
        guard !isOver else { return true }
        sources = found
        store.watch(found.map(\.display), run: number)
        letGoOfOldStreams()
        for source in found { await keepRunning(source) }
        guard !found.isEmpty else {
            await cope(with: .failed("there is no display"))
            return false
        }
        // Asks the streams, not the search: one that was still starting has kept its old filter.
        return running.values.allSatisfy(\.source.hidesWisp)
    }

    /// Of a display that is gone or not what it was, and of every display after sleep: a stream may live through that and still
    /// never send anything again.
    private func letGoOfOldStreams() {
        let displays = sources.map(\.display)
        for (id, old) in running where needsNewStreams || !displays.contains(old.source.display) {
            running[id] = nil
            if old.isUp { Task { await old.stream.stop() } }
        }
        needsNewStreams = false
    }

    private func keepRunning(_ source: any DisplaySource) async {
        guard !isOver else { return }
        guard let current = running[source.display.id] else { return start(source) }
        guard source.hidesWisp, !current.source.hidesWisp, current.isUp else { return }
        do {
            try await current.stream.leaveOut(wispIn: source)
            guard running[source.display.id]?.number == current.number else { return }
            running[source.display.id] = current.with(source: source)
        } catch {
            await lose(current.number, of: source.display.id, because: error)
        }
    }

    // MARK: - The streams

    private func start(_ source: any DisplaySource) {
        lastStream += 1
        let (number, id) = (lastStream, source.display.id)
        let intake = FrameIntake(store: store, display: source.display, run: self.number, clock: clock)
        let stream = source.stream { [weak self] event in
            do { try intake.take(event) } catch {
                guard let self else { return }
                Task { await self.lose(number, of: id, because: error) }
            }
        }
        running[id] = Running(number: number, source: source, stream: stream, isUp: false)
        Task { await bringUp(stream, number, of: id) }
    }

    private func bringUp(_ stream: any DisplayStreaming, _ number: Int, of id: CGDirectDisplayID) async {
        do { try await stream.start() } catch { return await lose(number, of: id, because: error) }
        guard let current = running[id], current.number == number else { return await stream.stop() }
        running[id] = current.with(isUp: true)
    }

    /// Does nothing about a stream that nobody wants any more.
    private func lose(_ number: Int, of id: CGDirectDisplayID, because error: Error) async {
        guard let lost = running[id], lost.number == number else { return }
        running[id] = nil
        Task { await lost.stream.stop() }  // it may only have sent something useless
        searchAgain()
        await cope(with: LiveFeedError(capturing: error))
    }

    private func cope(with problem: LiveFeedError) async {
        switch problem {
        case .endedByUser, .notAllowed: await giveUp(because: problem)
        // If there is another stream, it may still bring a first frame.
        default: if running.isEmpty { store.endStart(because: problem, run: number) }
        }
    }

    private func giveUp(because problem: LiveFeedError) async {
        store.end(problem, run: number)
        await end()
    }

    // MARK: - A single picture

    /// Takes one and puts it into the store. Its time is the moment it was asked for, so it is never said to be newer than it
    /// is. Does nothing about a display that is gone.
    func takePicture(of display: CGDirectDisplayID) async throws {
        guard let source = sources.first(where: { $0.display.id == display }) else { return }
        do {
            guard screens.isAllowed else { throw LiveFeedError.notAllowed }
            let asked = clock.now
            let buffer = try await source.picture()
            try FrameIntake(store: store, display: source.display, run: number, clock: clock).add(buffer, at: asked)
        } catch {
            let problem = LiveFeedError(capturing: error)
            if problem == .notAllowed || problem == .endedByUser { await giveUp(because: problem) }
            throw problem
        }
    }
}
