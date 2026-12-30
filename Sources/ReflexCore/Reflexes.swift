import CoreGraphics
import Foundation
import ImageIO
import LiveWatchCore
import os
import WispHandsCore

/// The live side of one program, opened by the Mac for it alone.
public struct ReflexScene: Sendable {
    /// Where it works, in pixels of Claude's picture.
    public let area: PixelRect
    public let eyes: any ReflexEyes
    public let others: any SecondEyes
    /// Whether something lies over the window by now, or it has moved or lost the front.
    public let around: @Sendable () -> ReflexSurroundings
    /// Whether a click below something that floats reaches the window all the same. Asks an app.
    public let reaches: @Sendable (CGPoint) -> Bool
    /// Whether the window shows another site than at the beginning.
    public let hasLeft: @Sendable () async -> Bool
    /// Never to be clicked, in Quartz points.
    public let closed: [CGRect]
    /// Where the pointer was, to be put back there.
    public let pointer: CGPoint?
    /// Ends everything that this has begun.
    public let close: @Sendable () async -> Void

    public init(
        area: PixelRect, eyes: any ReflexEyes, others: any SecondEyes = NoSecondEyes(), closed: [CGRect] = [], pointer: CGPoint? = nil,
        around: @escaping @Sendable () -> ReflexSurroundings = { ReflexSurroundings() }, reaches: @escaping @Sendable (CGPoint) -> Bool = { _ in false },
        hasLeft: @escaping @Sendable () async -> Bool = { false }, close: @escaping @Sendable () async -> Void = {}
    ) {
        (self.area, self.eyes, self.others, self.closed, self.pointer, self.around, self.reaches) = (area, eyes, others, closed, pointer, around, reaches)
        (self.hasLeft, self.close) = (hasLeft, close)
    }

    /// Why it must not go on now.
    func trouble(clickedAt place: CGPoint?) -> ReflexRefusal? {
        let around = around()
        return around.refusal ?? place.flatMap { around.floats(over: $0) && !reaches($0) ? .covered : nil }
    }
}

/// Makes the scene for a program. The real one is in ReflexMac.
public protocol ReflexOpening: Sendable {
    /// Captures nothing yet.
    func getReady()
    /// Returns once there is a first live picture. Throws `ReflexRefusal`.
    func open(_ place: ReflexPlace, _ way: ReflexWay) async throws -> ReflexScene
}

/// Runs the programs of Claude's: each on a thread of its own, with somebody beside it who watches the window.
public final class Reflexes: ReflexRunning {
    private static let log = Logger(subsystem: "com.valen.wisp", category: "reflex")

    private let opener: any ReflexOpening, reader: any PictureReading, clock: any ReflexClock
    private let bench: SolverBench, engines: any EngineOpening
    /// What stands in the picture that Claude is looking at, read while it still writes.
    private let early = OSAllocatedUnfairLock<EarlyReading?>(initialState: nil)

    private struct EarlyReading: Sendable {
        let jpeg: Data
        let words: Task<[SeenWords], Never>
    }

    /// - Parameters:
    ///   - shelf: Where solvers that have worked are kept.
    ///   - engines: Programs of others that play better than one that is written on the spot.
    public init(opener: any ReflexOpening, reader: any PictureReading, clock: any ReflexClock, shelf: any SolverKeeping = NoShelf(), engines: any EngineOpening = NoEngines()) {
        (self.opener, self.reader, self.clock, bench, self.engines) = (opener, reader, clock, SolverBench(shelf), engines)
    }

    public func tryOut(_ solver: SolverOrder) { bench.tryOut(SolverText(name: solver.name, code: solver.code)) }

    public func getReady(for look: ScreenLook) {
        opener.getReady()
        guard let window = look.list.app?.frame, let picture = look.pictures.first(where: { $0.screen.frame.contains(CGPoint(x: window.midX, y: window.midY)) }) else { return }
        early.withLock { $0 = reading(of: picture) }
    }

    /// Also warms up the recognizer, whose first reading takes a fifth of a second.
    private func reading(of picture: HandsPicture) -> EarlyReading {
        let reader = reader
        return EarlyReading(jpeg: picture.jpeg, words: Task.detached(priority: .userInitiated) {
            guard let whole = Self.given(picture, in: PixelRect(x: 0, y: 0, width: picture.screen.pixelWidth, height: picture.screen.pixelHeight)) else { return [] }
            _ = reader.numbers(whole, in: PixelRect(x: 0, y: 0, width: 200, height: 100))
            return reader.lines(whole, in: whole.frame)
        })
    }

    private static func given(_ picture: HandsPicture, in area: PixelRect) -> ColorPicture? {
        guard let source = CGImageSourceCreateWithData(picture.jpeg as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        return ColorPicture(image, whole: (picture.screen.pixelWidth, picture.screen.pixelHeight), frame: area, at: 0, serial: 0)
    }

    public func run(_ order: ReflexOrder, at place: ReflexPlace, _ way: ReflexWay) async -> ReflexReport {
        let scene: ReflexScene
        do { scene = try await opener.open(place, way) } catch {
            return ReflexReport(end: .refused((error as? ReflexRefusal) ?? .noPictures))
        }
        let report = await run(order, at: place, way, in: scene)
        await scene.close()
        // Only what kind of end it was: a sentence of the program could hold words of the page.
        Self.log.notice("A reflex ran \(report.seconds, format: .fixed(precision: 1)) s: \(report.clicks) clicks, \(report.keys) keys, \(report.end.kind, privacy: .public)")
        return report
    }

    private func run(_ order: ReflexOrder, at place: ReflexPlace, _ way: ReflexWay, in scene: ReflexScene) async -> ReflexReport {
        let whole = scene.area, frame = place.screen.place(of: whole)
        let words = await wordsThere(place, in: whole)
        if let refusal = ReflexGuard.refusal(in: place.list, words: words.map(\.text), area: frame) { return ReflexReport(end: .refused(refusal)) }
        let fence = ReflexFence(always: scene.closed)
        fence.close(ReflexGuard.outOfBounds(in: place.list))
        let given = place.seen.flatMap { Self.given($0, in: whole) }
        let written = words.map(\.text) + [place.app.window].compactMap { $0 } + place.list.elements.map(\.name)
        return await onThread { [clock, reader, bench, engines] in
            let hands = GateHands(way, screen: place.screen, area: whole, app: place.app, fence: fence, clock: clock, lookout: ReflexLookout(scene, clock))
            let trace = ReflexTrace(order, given: place.seen?.jpeg, area: whole, screen: place.screen, eyes: scene.eyes, clock: clock)
            hands.trace = trace
            let parts = ReflexParts(clock: clock, eyes: scene.eyes, reader: reader, others: scene.others, hands: hands, isAllowed: hands.checkIsAllowed, isStopped: { way.gate.stopReason != nil || way.rest.breaksOff || fence.trouble != nil })
            guard let reflex = Reflex(parts, area: whole, given: given, words: words, seconds: Double(order.seconds)), let script = ReflexScript(reflex, desk: SolverDesk(bench: bench, engines: engines, reader: reader, unfair: { FairPlay.refusal($0, words: written) })) else {
                return ReflexReport(end: .refused(.noPictures))
            }
            let side = Self.watch(ReflexWatch(
                fence: fence, app: place.app, area: frame, at: clock.now(), around: { scene.trouble(clickedAt: way.gate.toScreen.pointer) },
                list: { way.listNow(within: 0.4) },
                words: { scene.eyes.newest.map { reader.lines($0, in: whole).map(\.text) } ?? [] },
                hasLeft: { GateHands.answer(within: 0.4, scene.hasLeft) ?? false }
            ), clock)
            defer { side.end() }
            let end = script.run(order.script) { way.gate.stopReason != nil || way.rest.breaksOff || fence.trouble != nil || clock.now() > reflex.end }
            trace?.end("\(end), \(hands.clicks) clicks")
            Self.putBack(scene.pointer, hands, way.gate)
            return ReflexReport(end: end, clicks: hands.clicks, keys: hands.keys, seconds: clock.now() - reflex.begin, finding: reflex.finding)
        }
    }

    /// Read ahead of time mostly. Otherwise nobody waits for long: the watch reads as well.
    private func wordsThere(_ place: ReflexPlace, in area: PixelRect) async -> [SeenWords] {
        guard let seen = place.seen else { return [] }
        let early = early.withLock { $0 }
        let reading = early?.jpeg == seen.jpeg ? early : nil
        let words = await (reading ?? self.reading(of: seen)).words.value
        return words.filter { area.contains(x: $0.box.midX, y: $0.box.midY) }
    }

    /// Unless they have it in their hand by now.
    private static func putBack(_ pointer: CGPoint?, _ hands: GateHands, _ gate: InputGate) {
        guard let pointer, hands.clicks > 0, gate.stopReason == nil else { return }
        do { try gate.post(.move(to: pointer)) } catch { log.notice("The pointer stayed where it was") }
    }

    // MARK: - Threads

    private func onThread(_ work: @escaping @Sendable () -> ReflexReport) async -> ReflexReport {
        await withCheckedContinuation { done in
            let thread = Thread { autoreleasepool { done.resume(returning: work()) } }
            (thread.stackSize, thread.qualityOfService, thread.name) = (4 << 20, .userInteractive, "wisp.reflex")
            thread.start()
        }
    }

    private struct Side {
        let isOver: OSAllocatedUnfairLock<Bool>
        func end() { isOver.withLock { $0 = true } }
    }

    private static func watch(_ watch: ReflexWatch, _ clock: any ReflexClock) -> Side {
        let side = Side(isOver: OSAllocatedUnfairLock(initialState: false))
        let work = Unchecked(watch)
        let thread = Thread {
            var watch = work.value
            while !side.isOver.withLock({ $0 }), watch.look(at: clock.now()) { Thread.sleep(forTimeInterval: 0.1) }
        }
        thread.qualityOfService = .userInitiated
        thread.start()
        return side
    }

    private struct Unchecked<Value>: @unchecked Sendable {  // handed to one thread, and used nowhere else
        let value: Value
        init(_ value: Value) { self.value = value }
    }
}

extension ScreenFrame {
    /// Where those pixels are on the desktop.
    func place(of part: PixelRect) -> CGRect {
        let (across, down) = (frame.width / Double(pixelWidth), frame.height / Double(pixelHeight))
        return CGRect(x: frame.minX + Double(part.x) * across, y: frame.minY + Double(part.y) * down, width: Double(part.width) * across, height: Double(part.height) * down)
    }
}
