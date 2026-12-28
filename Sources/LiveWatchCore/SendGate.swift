import CoreGraphics
import Dispatch
import Foundation
import WispHandsCore

/// Takes the pictures of a task, and of each screen only what Claude does not have yet: all of it, the part that changed, or
/// nothing. Remembers what Claude has, in memory and for this answer only.
///
/// The camera takes the first pictures of every answer, and all of them until the live view has begun. They go through here as well, so
/// that a place Claude names is always looked up in the picture that Claude has, whoever took it.
///
/// A picture that was taken is not one that Claude has: the hands leave out a screen that turned out not to matter, and a head
/// start takes looks that it then throws away. So only what goes through `send` counts. The hands also go by the number of the
/// screen, while a part has one of its own. They get it under its screen's number, and `send` puts that right.
public actor SendGate: PictureTaking, SentPictures {
    /// A picture that was decided on but is not made yet.
    private struct Order: Sendable {
        let screen: ScreenFrame
        /// The whole screen it belongs to, under the number that was asked for.
        let owner: ScreenFrame
        /// What Claude has once it gets it. Nil for an overview, whose pixels lead nowhere exactly.
        let content: SentPicture?
        let label: String
        let jpeg: @Sendable () throws -> Data
    }

    /// An answer, and whether its connection keeps the pictures of the turns before.
    struct NewAnswer: Sendable {
        let number: Int
        let memory: PictureMemory
    }

    /// A picture that was handed out, and may or may not go to Claude.
    private struct Offer {
        /// As the hands have it. Its label names its own number, so no two offers are alike.
        let handedOut: HandsPicture
        let picture: HandsPicture
        let content: SentPicture?
    }

    private let frames: any LiveFrames
    private let comparing: any PictureComparing
    private let hasOverview: Bool
    private let oldest: Duration
    private let clock: any WatchClock
    private let pointer: @Sendable () -> CGPoint
    private let cursors: @Sendable (CGDirectDisplayID) async -> [PixelRect]
    private var memory: PictureMemory
    private var record = SentRecord()
    private var offers: [Offer] = []
    /// What Claude has from the camera, by number. A JPEG is only read once somebody needs to know what it shows.
    private var unread: [Int: HandsPicture] = [:]
    /// Whether the hands go by what is known here. Not before the live view has begun, and not after its end.
    public private(set) var isOpen = false
    /// The app's number for the answer that all of this belongs to.
    private var answer = 0
    /// Counts how often everything was forgotten, so that a look which outlives its task is noticed.
    private var task = 0

    /// `pointer` is in Quartz points. `oldest` is how long ago a frame may last have been true: longer than nothing only when
    /// the screen has settled before each look. With `overview`, each part comes with a small gray picture of the whole screen;
    /// Claude still has the last whole one, so that is off at first. `cursors` says where one blinks on a display: that alone is
    /// nothing new.
    public init(
        frames: any LiveFrames, comparing: any PictureComparing, memory: PictureMemory, overview: Bool = false,
        oldest: Duration = WatchTiming.present, clock: any WatchClock = SystemWatchClock(),
        cursors: @escaping @Sendable (CGDirectDisplayID) async -> [PixelRect] = { _ in [] },
        pointer: @escaping @Sendable () -> CGPoint
    ) {
        self.frames = frames
        self.comparing = comparing
        self.memory = memory
        hasOverview = overview
        self.oldest = oldest
        self.clock = clock
        self.cursors = cursors
        self.pointer = pointer
    }

    // MARK: - The answer

    /// A new answer. What was known before means nothing for it. `memory` is that of the connection that is on now.
    public func begin(_ answer: Int = 0, memory: PictureMemory) {
        forget()
        (self.answer, self.memory) = (answer, memory)
    }

    /// The live view has begun, in the middle of that answer. `displays` are the hands' screens, number 1 first. From here on the hands
    /// go by what Claude has, and that is still what the camera took. Throws `CancellationError` if the answer has ended meanwhile.
    public func open(on displays: [CGDirectDisplayID], for answer: Int = 0) async throws {
        guard answer == self.answer else { throw CancellationError() }
        let task = task
        let read = await Self.read(unread.values.map(\.jpeg))
        guard task == self.task else { throw CancellationError() }
        record = SentRecord().numbering(displays)
        offers = []
        isOpen = true
        // A turn may have gone out in the meantime. What came with it is read when it is needed.
        for picture in Array(unread.values) {
            if let gray = read[picture.jpeg] { note(picture, showing: gray) }
        }
    }

    /// The parts that Claude has, by number, and where each lies on its screen. For what draws on the screen.
    public var origins: [Int: PartOrigin] { record.origins }

    /// Claude gets exactly these now. Returns them as Claude has to know them, each part with its own number and size. Every
    /// turn has to go through here right before it goes out, and the look for the next one is only taken after that.
    /// `LiveParts.brain` does the first, the hands and the head start the second.
    public func send(_ pictures: [HandsPicture]) -> [HandsPicture] {
        let sent = pictures.map { picture in offers.first { $0.handedOut.isSame(as: picture) } }
        let out = zip(pictures, sent).map { $1?.picture ?? $0 }
        // Of the camera's, what is known under its number is not what Claude sees there now.
        let strange = zip(pictures, sent).filter { $1 == nil }.map(\.0)
        // Without a memory Claude has nothing but these. A place on another screen can only be one from the list.
        let numbers = Set(out.map(\.screen.number))
        let gone = memory == .forgotten ? record.known.subtracting(numbers) : []
        record = record.forgetting(strange.map(\.screen.number) + gone).having(
            sent.compactMap { $0?.content }, numbers: sent.compactMap { $0?.picture.screen.number }
        )
        unread = (memory == .forgotten ? [:] : unread.filter { !numbers.contains($0.key) })
            .merging(strange.map { ($0.screen.number, $0) }) { $1 }
        offers = []
        return out
    }

    /// The look of a turn that goes out now, as Claude has to know it, and the parts that Claude can name from now on. Nil as long as
    /// the camera takes the pictures: then the look stays as it is. `answer` is the one that begins with this turn.
    func sending(_ look: ScreenLook, beginning answer: NewAnswer?) -> (look: ScreenLook, origins: [Int: PartOrigin])? {
        if let answer { begin(answer.number, memory: answer.memory) }
        let pictures = send(look.pictures)
        guard isOpen else { return nil }
        var known = ScreenLook(pictures: pictures, screens: known(look.screens), list: look.list, takenAt: look.takenAt)
        (known.isBlind, known.isCursorTheirs) = (look.isBlind, look.isCursorTheirs)
        return (known, origins)
    }

    /// The hands' screens as Claude knows them. If one has been unplugged, the hands have another in its place, under its number.
    /// In the list that Claude gets, a place has to have the number of the picture that shows it.
    public func known(_ screens: [ScreenFrame]) -> [ScreenFrame] {
        let there = frames.displays.map(\.id)
        let numbers = Set(screens.map(\.number)).union(record.displays.compactMap(record.number))
        return numbers.sorted().compactMap { number in
            let given = screens.first { $0.number == number }
            guard let display = record.display(of: number) else { return given }
            guard there.isEmpty || there.contains(display) else { return nil }
            return record.picture(number: number)?.screen ?? given
        }
    }

    /// The hands go by nothing of this any more. No picture is kept, and a look that is still under way fails.
    public func forget() {
        task += 1
        (record, offers, unread, isOpen) = (SentRecord(), [], [:], false)
    }

    /// The same, unless another answer has begun since.
    public func forget(_ answer: Int) {
        if answer == self.answer { forget() }
    }

    // MARK: - The camera's pictures

    /// Off this actor and all at once, because it takes a few milliseconds and a step may be asking something meanwhile.
    private static func read(_ jpegs: [Data]) async -> [Data: GrayImage] {
        await withTaskGroup(of: (Data, GrayImage?).self) { group in
            for jpeg in Set(jpegs) { group.addTask { (jpeg, GrayImage(jpeg: jpeg)) } }
            return await group.reduce(into: [:]) { $0[$1.0] = $1.1 }
        }
    }

    /// Now it is known what that picture of the camera shows. One that does not have the size that Claude was told is of no use.
    private func note(_ picture: HandsPicture, showing gray: GrayImage?) {
        let screen = picture.screen
        unread[screen.number] = nil
        guard let gray, gray.width == screen.pixelWidth, gray.height == screen.pixelHeight,
              let display = record.display(of: screen.number), record.number(of: display) == screen.number else { return }
        let content = SentPicture(screen: screen, display: display, part: gray.bounds, gray: gray)
        record = record.having([content], numbers: [screen.number])
    }

    /// What Claude has of whole screens.
    func wholes() -> [SentPicture] { record.displays.compactMap(record.number).compactMap(record.picture) }

    // MARK: - The turns after the first

    /// Also takes the number of a part and then means its screen. If that screen has been unplugged, it shows the ones that are
    /// left, where its windows are now.
    public func pictures(of screen: Int?) async throws -> [HandsPicture] {
        let (task, pointer) = (task, pointer())
        let fresh = try await freshFrames(for: screen, seenAfter: clock.now - oldest, pointer: pointer)
        let cursors = await places(ofCursorsOn: fresh)
        guard task == self.task else { throw CancellationError() }
        let asked = screen.flatMap { record.display(of: $0) }.flatMap { record.number(of: $0) }
        let (taken, orders) = fresh.reduce((record, [Order]())) { sofar, frame in
            let need = need(for: frame, having: sofar.0, cursors: cursors[frame.display.id] ?? [])
            let (next, orders) = look(at: frame, for: asked, need: need, having: sofar.0, pointer: pointer)
            return (next, sofar.1 + orders)
        }
        let new = zip(try Self.developed(orders), orders).map { picture, order in
            Offer(
                handedOut: HandsPicture(jpeg: picture.jpeg, label: picture.label, screen: order.owner), picture: picture,
                content: order.content
            )
        }
        record = taken
        offers += new
        return new.map(\.handedOut)
    }

    public func picture(number: Int) -> SentPicture? {
        if isOpen, let picture = unread[number] { note(picture, showing: GrayImage(jpeg: picture.jpeg)) }
        return record.picture(number: number)
    }

    private func freshFrames(
        for screen: Int?, seenAfter moment: ContinuousClock.Instant, pointer: CGPoint
    ) async throws -> [LiveFrame] {
        if screen == nil || record.displays.isEmpty {
            record = record.numbering(Self.pointerFirst(frames.displays, pointer, \.self).map(\.id))
        }
        if let screen {
            guard let display = record.display(of: screen) else { throw LiveFeedError.noSuchDisplay }
            do { return [try await frames.frame(of: display, seenAfter: moment)] } catch LiveFeedError.noSuchDisplay {
                record = record.lending(display).numbering(frames.displays.map(\.id))
            }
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

    /// Takes the numbers that the pictures need. What they show only counts once they are sent. `asked` is the screen that the
    /// hands want to see, or nil for all.
    private func look(
        at frame: LiveFrame, for asked: Int?, need: PictureNeed, having record: SentRecord, pointer: CGPoint
    ) -> (SentRecord, [Order]) {
        let record = record.numbering([frame.display.id])
        guard let number = record.number(of: frame.display.id) else { return (record, []) }
        let owner = frame.display.numbered(asked ?? number)
        switch need {
        case .nothing: return (record, [])
        case let .part(area):
            if let part = part(area, of: frame, number: number, owner: owner, having: record, pointer: pointer) { return part }
        case .whole: break
        }
        return (record, [whole(frame, number: number, of: record.displays.count, owner: owner, pointer: pointer)])
    }

    private func need(for frame: LiveFrame, having record: SentRecord, cursors: [PixelRect]) -> PictureNeed {
        // Once others were shown under its number, only a picture of its own puts that right again.
        guard memory == .kept, let known = record.whole(of: frame.display), !record.isLent(frame.display.id) else {
            return .whole
        }
        let new = comparing.areas(from: known.picture.gray, to: frame.gray)
        return SendRule.need(
            new: new.filter { area in !cursors.contains { $0.contains(area) } }, in: frame.display.bounds,
            partsSinceWhole: known.partsSince, hasNumber: record.numbersLeft >= (hasOverview ? 2 : 1)
        )
    }

    private func places(ofCursorsOn frames: [LiveFrame]) async -> [CGDirectDisplayID: [PixelRect]] {
        guard memory == .kept else { return [:] }
        var places: [CGDirectDisplayID: [PixelRect]] = [:]
        for frame in frames { places[frame.display.id] = await cursors(frame.display.id) }
        return places
    }

    /// Nil when it does not lie in the frame. `number` is that of the whole screen.
    private func part(
        _ area: PixelRect, of frame: LiveFrame, number: Int, owner: ScreenFrame, having record: SentRecord, pointer: CGPoint
    ) -> (SentRecord, [Order])? {
        let display = frame.display
        guard frame.gray.bounds == display.bounds, let gray = frame.gray.cropped(to: area),
              gray.width == area.width, gray.height == area.height else { return nil }
        let (next, own) = record.takingNumber(for: display.id)
        let (screen, tip) = (display.numbered(own, showing: area), Self.tip(of: pointer, on: display))
        let order = Order(
            screen: screen, owner: owner,
            content: SentPicture(screen: screen, display: display.id, part: area, gray: gray),
            label: PicturePrompt.label(part: own, of: number)
        ) {
            try frame.picture.jpeg(of: area, pointer: tip)
        }
        guard hasOverview else { return (next, [order]) }
        let (last, small) = next.takingNumber(for: display.id)
        let overview = Order(
            screen: SmallOverview.screen(number: small, of: display), owner: owner, content: nil,
            label: PicturePrompt.label(overview: small, of: number)
        ) { [gray = frame.gray] in
            try SmallOverview.jpeg(of: gray)
        }
        return (last, [order, overview])
    }

    private func whole(_ frame: LiveFrame, number: Int, of count: Int, owner: ScreenFrame, pointer: CGPoint) -> Order {
        let (display, tip) = (frame.display, Self.tip(of: pointer, on: frame.display))
        let screen = display.numbered(number)
        let content = SentPicture(screen: screen, display: display.id, part: display.bounds, gray: frame.gray)
        let label = PicturePrompt.label(number: number, of: count, hasPointer: tip != nil)
        return Order(screen: screen, owner: owner, content: content, label: label) {
            try frame.picture.jpeg(of: display.bounds, pointer: tip)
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

private extension HandsPicture {
    func isSame(as other: HandsPicture) -> Bool {
        screen == other.screen && label == other.label && jpeg == other.jpeg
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
