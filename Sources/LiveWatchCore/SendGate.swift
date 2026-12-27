import CoreGraphics
import Dispatch
import Foundation
import WispHandsCore

/// Takes the pictures of a task and sends only what Claude does not have yet: a whole screen, the part that changed, or
/// nothing. Remembers what was sent, in memory and for this task only.
public actor SendGate: PictureTaking, SentPictures {
    /// A picture that was decided on but is not made yet.
    private struct Order: Sendable {
        let screen: ScreenFrame
        let label: String
        let jpeg: @Sendable () throws -> Data
    }

    private let frames: any LiveFrames
    private let comparing: any PictureComparing
    private let memory: PictureMemory
    private let hasOverview: Bool
    private let clock: any WatchClock
    private let pointer: @Sendable () -> CGPoint
    private var record = SentRecord()
    /// Counts the tasks, so that a look which outlives its task is noticed.
    private var task = 0

    /// `pointer` is in Quartz points. With `overview`, each part comes with a small gray picture of the whole screen. Claude
    /// still has the last whole picture, so that is off at first.
    public init(
        frames: any LiveFrames, comparing: any PictureComparing, memory: PictureMemory, overview: Bool = false,
        clock: any WatchClock = SystemWatchClock(), pointer: @escaping @Sendable () -> CGPoint
    ) {
        self.frames = frames
        self.comparing = comparing
        self.memory = memory
        hasOverview = overview
        self.clock = clock
        self.pointer = pointer
    }

    // MARK: - The first turn

    /// Whole pictures, the screen with the pointer first and as number 1. Remembers nothing.
    public static func pictures(of frames: [LiveFrame], pointer: CGPoint) throws -> [HandsPicture] {
        guard !frames.isEmpty else { throw LiveFeedError.noSuchDisplay }
        return try developed(pointerFirst(frames, pointer, \.display).enumerated().map { index, frame in
            whole(frame, number: index + 1, of: frames.count, pointer: pointer)
        })
    }

    /// A new task: Claude has exactly what `pictures(of:pointer:)` makes of these.
    public func begin(with frames: [LiveFrame], pointer: CGPoint) {
        task += 1
        record = Self.pointerFirst(frames, pointer, \.display).reduce(SentRecord()) { $0.addingWhole(of: $1).record }
    }

    // MARK: - The turns after it

    /// Also takes the number of a part and then means its screen. What is returned counts as seen.
    public func pictures(of screen: Int?) async throws -> [HandsPicture] {
        let (task, pointer) = (task, pointer())
        let moment = clock.now - WatchTiming.present
        let fresh = try await freshFrames(for: screen, seenAfter: moment, pointer: pointer)
        guard task == self.task else { throw CancellationError() }
        let (seen, orders) = fresh.reduce((record, [Order]())) { sofar, frame in
            let (seen, orders) = look(at: frame, having: sofar.0, pointer: pointer)
            return (seen, sofar.1 + orders)
        }
        let pictures = try Self.developed(orders)
        record = seen
        return pictures
    }

    /// Nil also for a display that has moved or changed its size since: its pixels would lead to another place.
    public func picture(number: Int) -> SentPicture? {
        guard let picture = record.picture(number: number) else { return nil }
        if let display = frames.newest(of: picture.display)?.display, record.whole(of: display) == nil { return nil }
        return picture
    }

    private func freshFrames(
        for screen: Int?, seenAfter moment: ContinuousClock.Instant, pointer: CGPoint
    ) async throws -> [LiveFrame] {
        if screen == nil || record.displays.isEmpty {
            record = record.numbering(Self.pointerFirst(frames.displays, pointer, \.self).map(\.id))
        }
        if let screen {
            guard let display = record.display(of: screen) else { throw LiveFeedError.noSuchDisplay }
            return [try await frames.frame(of: display, seenAfter: moment)]
        }
        let displays = record.displays
        guard !displays.isEmpty else { throw LiveFeedError.off }
        let found = try await Self.frames(of: displays, from: frames, seenAfter: moment)
        guard !found.isEmpty else { throw LiveFeedError.noSuchDisplay }
        return Self.pointerFirst(found, pointer, \.display)
    }

    /// All at once, as each may have to wait for its stream. In the order asked for, without those that are unplugged.
    private static func frames(
        of displays: [CGDirectDisplayID], from source: any LiveFrames, seenAfter moment: ContinuousClock.Instant
    ) async throws -> [LiveFrame] {
        try await withThrowingTaskGroup(of: LiveFrame?.self) { group in
            for display in displays {
                group.addTask {
                    do {
                        return try await source.frame(of: display, seenAfter: moment)
                    } catch LiveFeedError.noSuchDisplay {
                        return nil  // not one of all screens any more
                    }
                }
            }
            let found = try await group.reduce(into: [CGDirectDisplayID: LiveFrame]()) { found, frame in
                if let frame { found[frame.display.id] = frame }
            }
            return displays.compactMap { found[$0] }
        }
    }

    // MARK: - What to send

    private func look(at frame: LiveFrame, having record: SentRecord, pointer: CGPoint) -> (SentRecord, [Order]) {
        let need = need(for: frame, having: record)
        if need == .nothing { return (record, []) }
        if case let .part(area) = need, let sent = part(area, of: frame, having: record, pointer: pointer) { return sent }
        let (next, screen) = record.addingWhole(of: frame)
        return (next, [Self.whole(frame, number: screen.number, of: next.displays.count, pointer: pointer)])
    }

    private func need(for frame: LiveFrame, having record: SentRecord) -> PictureNeed {
        guard memory == .kept, let known = record.whole(of: frame.display) else { return .whole }
        return SendRule.need(
            new: comparing.areas(from: known.picture.gray, to: frame.gray), in: frame.display.bounds,
            partsSinceWhole: known.partsSince, hasNumber: record.numbersLeft >= (hasOverview ? 2 : 1)
        )
    }

    /// Nil when it cannot be a part of the picture that Claude has.
    private func part(
        _ area: PixelRect, of frame: LiveFrame, having record: SentRecord, pointer: CGPoint
    ) -> (SentRecord, [Order])? {
        let display = frame.display
        guard let number = record.number(of: display.id),
              let (next, screen) = record.addingPart(area, of: frame) else { return nil }
        let tip = Self.tip(of: pointer, on: display)
        let order = Order(screen: screen, label: PicturePrompt.label(part: screen.number, of: number)) {
            try frame.picture.jpeg(of: area, pointer: tip)
        }
        guard hasOverview else { return (next, [order]) }
        let (last, small) = next.takingNumber(for: display.id)
        let overview = Order(
            screen: SmallOverview.screen(number: small, of: display),
            label: PicturePrompt.label(overview: small, of: number)
        ) { [gray = frame.gray] in
            try SmallOverview.jpeg(of: gray)
        }
        return (last, [order, overview])
    }

    private static func whole(_ frame: LiveFrame, number: Int, of count: Int, pointer: CGPoint) -> Order {
        let tip = tip(of: pointer, on: frame.display)
        let label = PicturePrompt.label(number: number, of: count, hasPointer: tip != nil)
        return Order(screen: frame.display.numbered(number), label: label) {
            try frame.picture.jpeg(of: frame.display.bounds, pointer: tip)
        }
    }

    // MARK: - Making the pictures

    /// All at once: one takes about 10 ms. The first error counts, and then none is sent.
    private static func developed(_ orders: [Order]) throws -> [HandsPicture] {
        let made = JPEGs(count: orders.count)
        DispatchQueue.concurrentPerform(iterations: orders.count) { index in
            made.set(Result { try orders[index].jpeg() }, at: index)
        }
        return try zip(orders, made.all).map { order, jpeg in
            HandsPicture(jpeg: try jpeg.get(), label: order.label, screen: order.screen)
        }
    }

    // MARK: - The pointer

    /// The one with the pointer goes to the front, the others stay in order.
    private static func pointerFirst<Item>(_ items: [Item], _ pointer: CGPoint, _ display: (Item) -> LiveDisplay) -> [Item] {
        guard let index = items.firstIndex(where: { display($0).frame.contains(pointer) }) else { return items }
        return [items[index]] + items[..<index] + items[(index + 1)...]
    }

    /// In pixels of the whole picture, or nil when it is on another display.
    private static func tip(of pointer: CGPoint, on display: LiveDisplay) -> CGPoint? {
        let frame = display.frame
        guard frame.contains(pointer) else { return nil }
        return CGPoint(
            x: (pointer.x - frame.minX) * Double(display.pixelWidth) / frame.width,
            y: (pointer.y - frame.minY) * Double(display.pixelHeight) / frame.height
        )
    }
}

/// Collects what several threads make.
private final class JPEGs: @unchecked Sendable {
    private let lock = NSLock()
    private var results: [Result<Data, Error>]

    init(count: Int) {
        results = Array(repeating: .failure(LiveFeedError.failed("a picture was not made")), count: count)
    }

    var all: [Result<Data, Error>] { lock.withLock { results } }

    func set(_ result: Result<Data, Error>, at index: Int) {
        lock.withLock { results[index] = result }
    }
}
