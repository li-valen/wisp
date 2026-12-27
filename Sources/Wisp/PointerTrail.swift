import AppKit
import Combine
import WispCore

/// What there is to see of the pointer's way, in AppKit global coordinates.
struct TrailScene: Equatable {
    struct Bead: Equatable {
        let place: CGPoint
        /// 1 where the pointer is now, 0 where the tail is gone.
        let life: CGFloat
    }

    var tail: [Bead] = []
    /// What counted, in the order it was made.
    var marks: [PointerMark] = []
    /// Whether the keys are still down, so that more can come at any moment.
    var isHeld = false

    var isEmpty: Bool { tail.isEmpty && marks.isEmpty }
}

/// Follows the pointer while the keys are held, and notices what the person circles while asking.
///
/// The pointer is only read during a hold, without a click, an event or a permission. The way stays in here and is forgotten with
/// the answer.
@MainActor
final class PointerTrail {
    @Published private(set) var scene = TrailScene()
    /// Whoever shows the trail. Nobody does in tests.
    var window: TrailWindow?
    /// Whatever calls `fade()`.
    var fades: AnyCancellable?

    private enum Limits {
        static let interval = 1.0 / 60
        /// The hand that holds the keys may push the mouse a little. That leaves no tail.
        static let start: CGFloat = 24
        static let tail = 0.4
    }

    /// One press of the keys, from its first moment.
    private struct Hold {
        var finder = PointerMarkFinder()
        var marks: [PointerMark] = []
        /// The last places, for the tail.
        var recent: [PointerSample] = []
        /// Where the pointer last rested. Nil while it has a tail.
        var origin: CGPoint?
    }

    private let pointer: () -> CGPoint
    private let isMotionReduced: () -> Bool
    private var hold: Hold?
    private var timer: Timer?

    init(
        pointer: @escaping () -> CGPoint = { NSEvent.mouseLocation },
        isMotionReduced: @escaping () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    ) {
        self.pointer = pointer
        self.isMotionReduced = isMotionReduced
    }

    deinit { timer?.invalidate() }

    /// Whether the pointer is being read.
    var isFollowing: Bool { timer != nil }

    /// Something counted in the hold that is going on, so the question will say so.
    var hasMarks: Bool { hold?.marks.isEmpty == false }

    // MARK: - One hold

    func begin() {
        stop()
        hold = Hold()
        read(at: ProcessInfo.processInfo.systemUptime)
        let timer = Timer(timeInterval: Limits.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.read(at: ProcessInfo.processInfo.systemUptime) }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// The keys were let go for a question. The marks stay until `fade()`.
    func finish() -> [PointerMark] {
        guard var last = hold else { return [] }
        let marks = last.finder.finish().map(last.marks.adding) ?? last.marks
        stop()
        show(TrailScene(marks: marks))
        return marks
    }

    /// The hold was no question after all. Does nothing after `finish()`.
    func drop() {
        guard hold != nil else { return }
        stop()
        show(TrailScene())
    }

    /// The answer begins, or there will be none. Never touches a new hold.
    func fade() {
        if hold == nil { show(TrailScene()) }
    }

    private func stop() {
        timer?.invalidate()
        (timer, hold) = (nil, nil)
    }

    /// Looks where the pointer is. The time is in seconds from any start.
    func read(at time: Double) {
        guard var now = hold else { return }
        let sample = PointerSample(pointer(), at: time)
        if let mark = now.finder.feed(sample) { now.marks = now.marks.adding(mark) }
        let tail = isMotionReduced() ? [] : Self.tail(to: sample, in: &now)
        hold = now
        show(TrailScene(tail: tail, marks: now.marks, isHeld: true))
    }

    private static func tail(to sample: PointerSample, in hold: inout Hold) -> [TrailScene.Bead] {
        let known = hold.recent.filter { sample.time - $0.time < Limits.tail }
        hold.recent = PointerPath(thinning: known + [sample]).samples
        guard hold.recent.count > 1 else {
            hold.origin = hold.origin ?? sample.place
            return []
        }
        if let origin = hold.origin {
            guard hypot(sample.place.x - origin.x, sample.place.y - origin.y) > Limits.start else { return [] }
            hold.origin = nil
        }
        // The newest places are where the pointer really is, however small its last step was.
        let shown = hold.recent.last == sample ? hold.recent : hold.recent + [sample]
        return shown.map { TrailScene.Bead(place: $0.place, life: 1 - (sample.time - $0.time) / Limits.tail) }
    }

    /// Nothing is drawn again while nothing changes.
    private func show(_ next: TrailScene) {
        if next != scene { scene = next }
    }
}
