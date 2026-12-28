import AppKit
import WispCanvas
import WispVisuals
import XCTest
@testable import WispPlayer

/// Time that a test moves by hand. A frame comes for every sixtieth of a second that passes while the clock runs.
@MainActor
final class HandClock: PlayerClock {
    private struct Alarm {
        let time: Double
        let act: @MainActor () -> Void
        let task: Task<Void, Never>
    }

    static let frame = 1.0 / 60
    private(set) var now = 100.0
    private(set) var frames = 0
    private var onFrame: ((Double) -> Void)?
    private var alarms: [Alarm] = []

    var isRunning: Bool { onFrame != nil }
    /// Alarms that nobody has taken back.
    var isWaited: Bool { alarms.contains { !$0.task.isCancelled } }

    func start(on _: NSView?, _ onFrame: @escaping (Double) -> Void) { self.onFrame = onFrame }
    func stop() { onFrame = nil }

    func after(_ seconds: Double, _ act: @escaping @MainActor () -> Void) -> Task<Void, Never> {
        let task = Task<Void, Never> {}
        alarms.append(Alarm(time: now + seconds, act: act, task: task))
        return task
    }

    func pass(_ seconds: Double) {
        let end = now + seconds
        while now < end - 1e-9 {
            now = min(now + Self.frame, end)
            let due = alarms.filter { $0.time <= now + 1e-9 }
            alarms = alarms.filter { $0.time > now + 1e-9 }
            due.filter { !$0.task.isCancelled }.forEach { $0.act() }
            guard let onFrame else { continue }
            frames += 1
            onFrame(now)
        }
    }
}

@MainActor
final class FakeScreen: PlayerScreen {
    var isSeen = true
    var displayScale: CGFloat = 1
    private(set) var plates: Plates?
    private(set) var prints: [Print] = []
    private(set) var isCovering = false

    func show(_ plates: Plates) { self.plates = plates }
    func show(_ print: Print) {
        XCTAssertNotNil(plates, "ink without paper")
        prints.append(print)
        isCovering = true
    }
    func clear() { (plates, isCovering) = (nil, false) }
}

@MainActor
class PlayerTestCase: XCTestCase {
    let clock = HandClock()
    lazy var desk = MotionDesk(clock: clock)

    override func setUp() async throws {
        desk.setting = { .automatic }
        desk.reducesMotion = { false }
    }

    nonisolated static let spoken = """
    @board plot "Closing in on the slope" -1..3 -1..7 play
    @put f x^2 "x^2"
    @put h 0.01 "h"
    @put P 1,f(1)
    @put Q 1+h,f(1+h)
    @put l 1+(f(1+h)-f(1))/h*(x-1) sage
    Take two points on the curve.
    @move run h 1.5
    Now the second one slides into the first.
    @move trace f
    Look at the line.
    """
    nonisolated static let offered = "@board sketch \"A turn\" -3..3 -2..2 offer\n@put s polygon 1,1 -1,1 -1,-1 1,-1\n@move turn s 90\n@move flip s 0,0 0,1 \"Then over\""
    nonisolated static let still = "@board plot \"Waves\"\n@put f sin(x)"

    /// Every state of a stage while its answer streams in, with the words said until then.
    func stages(_ answer: String) -> [Stage] {
        var splitter = VisualSplitter()
        var visual = LiveVisual()
        var stages: [Stage] = []
        for piece in splitter.feed(answer) + splitter.finish() {
            visual = visual.applying(piece)
            if let stage = visual.stage { stages.append(stage) }
        }
        return stages + [visual.finished().stage].compactMap { $0 }
    }

    func scene(_ answer: String) throws -> StageScene { StageScene(Reel(try XCTUnwrap(stages(answer).last)), painters: []) }

    /// The whole answer at once, on a card that is there since long ago.
    @discardableResult
    func open(_ answer: String, id: UUID = UUID(), screen: FakeScreen? = nil, _ occasion: MotionChoice.Occasion = .arrived) throws -> StagePlayer {
        desk.answerBegins()
        let player = desk.show(try scene(answer), for: id, occasion)
        if let screen { player.attach(screen) }
        return player
    }

    /// Lets the press and what it hands back to the main thread come to rest.
    func settle() async {
        for _ in 0 ..< 3 {
            await withCheckedContinuation { done in desk.press.prepare(EmptyPicture(), scale: 1) { _ in done.resume() } }
        }
    }

    func pass(_ seconds: Double) async {
        for _ in 0 ..< Int((seconds / HandClock.frame).rounded()) {
            clock.pass(HandClock.frame)
            await settle()
        }
    }
}

struct EmptyPicture: MovingPicture {
    var size = CGSize(width: 4, height: 4)
    var length = 0.0
    var keyTimes = [0.0]
    func drawPaper(in _: CGContext) {}
    func back(displayScale _: CGFloat) -> InkStill? { nil }
    func draw(in _: CGContext, at _: Double) {}
}
