import AppKit
import Combine
import WispCore

/// Follows the pointer while the keys are held, and notices what the person circles while asking. Only what counted is shown:
/// nothing hangs on the pointer or on the companion while they move.
///
/// The pointer is only read during a hold, without a click, an event or a permission. The way stays in here and is forgotten with
/// the answer.
@MainActor
final class PointerTrail {
    /// What is on the screens, in the order it was made.
    @Published private(set) var marks: [PointerMark] = []
    /// Whoever shows the marks. Nobody does in tests.
    var window: TrailWindow?
    /// Whatever calls `fade()`.
    var fades: AnyCancellable?

    private static let interval = 1.0 / 60

    /// One press of the keys, from its first moment.
    private struct Hold {
        var finder = PointerMarkFinder()
        var marks: [PointerMark] = []
        /// What was circled for the question that is still being answered. A quick tap of the keys must not take it away.
        var earlier: [PointerMark]
    }

    private let pointer: () -> CGPoint
    private var hold: Hold?
    private var timer: Timer?

    init(pointer: @escaping () -> CGPoint = { NSEvent.mouseLocation }) { self.pointer = pointer }

    deinit { timer?.invalidate() }

    /// Whether the pointer is being read.
    var isFollowing: Bool { timer != nil }

    /// Something counted in the hold that is going on, so the question will say so.
    var hasMarks: Bool { hold?.marks.isEmpty == false }

    /// Whether something counted already, or would if the keys went up now. Looking changes nothing.
    var isMarking: Bool {
        guard var finder = hold?.finder else { return false }
        return hasMarks || finder.finish() != nil
    }

    // MARK: - One hold

    func begin() {
        drop()
        hold = Hold(earlier: marks)
        read(at: ProcessInfo.processInfo.systemUptime)
        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.read(at: ProcessInfo.processInfo.systemUptime) }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// The keys were let go for a question. Its marks stay until `fade()`.
    func finish() -> [PointerMark] {
        guard var last = hold else { return [] }
        let found = last.finder.finish().map(last.marks.adding) ?? last.marks
        stop()
        show(found)
        return found
    }

    /// The hold was no question after all, and an answer that was coming goes on. Does nothing after `finish()`.
    func drop() {
        guard let hold else { return }
        stop()
        show(hold.earlier)
    }

    /// The answer begins, or there will be none. What is being circled for the next question stays.
    func fade() {
        hold?.earlier = []
        show(hold?.marks ?? [])
    }

    private func stop() {
        timer?.invalidate()
        (timer, hold) = (nil, nil)
    }

    /// Looks where the pointer is. The time is in seconds from any start.
    func read(at time: Double) {
        guard var now = hold else { return }
        if let mark = now.finder.feed(PointerSample(pointer(), at: time)) { now.marks = now.marks.adding(mark) }
        hold = now
        show(now.earlier + now.marks)
    }

    /// Nothing is drawn again while nothing changes.
    private func show(_ next: [PointerMark]) {
        if next != marks { marks = next }
    }
}
