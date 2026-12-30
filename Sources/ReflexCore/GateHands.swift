import CoreGraphics
import Foundation
import LiveWatchCore
import WispHandsCore

/// The clicks and keys of a program, through the gate of its task. Everything that must not be pressed ends the program, and nothing of it is posted.
final class GateHands: ReflexActing {
    /// How long what is known about the focus counts. It is looked at anew after every click, which can move it.
    private static let focusAge = 1.0
    /// macOS answers whoever asks an app. An app that hangs must not hold up a program for good.
    private static let patience = 0.5

    private let way: ReflexWay
    private let screen: ScreenFrame, area: PixelRect
    private let app: FrontApp
    private let fence: ReflexFence
    private let clock: any ReflexClock
    private let lookout: ReflexLookout?
    private(set) var clicks = 0, keys = 0
    private(set) var lastPlace: CGPoint?
    private var lastClick = -Double.infinity
    var trace: ReflexTrace?
    /// When letters, and Return, were last allowed for what has the focus.
    private var allowed: [Bool: Double] = [:]

    init(_ way: ReflexWay, screen: ScreenFrame, area: PixelRect, app: FrontApp, fence: ReflexFence, clock: any ReflexClock, lookout: ReflexLookout? = nil) {
        (self.way, self.screen, self.area, self.app, self.fence, self.clock, self.lookout) = (way, screen, area, app, fence, clock, lookout)
    }

    private func point(_ x: Int, _ y: Int) -> CGPoint? { screen.point(of: PicturePixel(x: Double(x), y: Double(y), screen: screen.number)) }

    func getReady(for burst: [PixelRect]) { lookout?.getReady(for: burst.compactMap { point($0.midX, $0.midY) }) }

    /// Throws after a stop. While the person talks to Wisp it waits.
    func checkIsAllowed() throws {
        if let trouble = fence.trouble { throw Over(end: .refused(trouble)) }
        try checkIsWanted()
        while way.rest.isOn {
            clock.sleep(until: clock.now() + 0.01)
            try checkIsWanted()
        }
    }

    private func checkIsWanted() throws {
        if way.gate.stopReason != nil { throw Over(end: .stopped) }
        if way.rest.breaksOff { throw Over(end: .theySpoke) }
    }

    func mayPress(_ text: String) throws {
        if let refusal = ReflexGuard.refusal(ofPressing: text, in: app) { throw Over(end: .refused(refusal)) }
    }

    func click(_ x: Int, _ y: Int) throws {
        guard area.contains(x: x, y: y), let point = point(x, y) else {
            throw Over(end: .broken("RangeError"))
        }
        if fence.isClosed(point) { throw Over(end: .refused(.risky(nil))) }
        guard clicks < ReflexLimits.clicks else { throw Over(end: .refused(.limit)) }
        let least = 1 / Double(ReflexLimits.clicksInASecond)
        if clock.now() - lastClick < least { clock.sleep(until: lastClick + least) }
        // Never a pause between press and release: a page that draws anew in between would lose the click.
        try post([.move(to: point), .buttonDown(.left, at: point), .buttonUp(.left, at: point)], at: point)
        (lastClick, lastPlace, clicks, allowed) = (clock.now(), point, clicks + 1, [:])
        trace?.note("click \(x),\(y)")
    }

    /// Slowly enough for a page to see that something is dragged. Both ends have to be free to be clicked.
    func drag(_ from: (x: Int, y: Int), _ to: (x: Int, y: Int)) throws {
        let steps = 4, pause = 0.012
        guard area.contains(x: from.x, y: from.y), area.contains(x: to.x, y: to.y), let start = point(from.x, from.y), let end = point(to.x, to.y) else {
            throw Over(end: .broken("RangeError"))
        }
        if fence.isClosed(start) || fence.isClosed(end) { throw Over(end: .refused(.risky(nil))) }
        guard clicks < ReflexLimits.clicks else { throw Over(end: .refused(.limit)) }
        try post([.move(to: start), .buttonDown(.left, at: start)], at: start)
        for step in 1...steps {
            clock.sleep(until: clock.now() + pause)
            let share = Double(step) / Double(steps)
            try post([.drag(.left, to: CGPoint(x: start.x + (end.x - start.x) * share, y: start.y + (end.y - start.y) * share))], at: end)
        }
        clock.sleep(until: clock.now() + pause)
        try post([.buttonUp(.left, at: end)], at: end)
        (lastClick, lastPlace, clicks, allowed) = (clock.now(), end, clicks + 1, [:])
        trace?.note("drag \(from.x),\(from.y) to \(to.x),\(to.y)")
    }

    func hover(_ x: Int, _ y: Int) throws {
        guard area.contains(x: x, y: y), let point = point(x, y) else { return }
        try post([.move(to: point)])
    }

    func press(_ chord: KeyChord) throws {
        let presses = [ChordKey.named(.enter), .named(.space)].contains(chord.key)
        try checkFocus(presses: presses)
        try post([.keyDown(chord), .keyUp(chord)])
        try count()
    }

    func press(_ chord: KeyChord, held seconds: Double) throws {
        guard seconds > 0 else { return try press(chord) }
        try checkFocus(presses: [ChordKey.named(.enter), .named(.space)].contains(chord.key))
        try post([.keyDown(chord)])
        clock.sleep(until: clock.now() + seconds)
        // Whatever has happened meanwhile, it must not stay down.
        do { try way.gate.lifts(chord) } catch { throw Over(end: .broken("Error")) }
        try count()
    }

    func type(_ letters: String) throws {
        try checkFocus(presses: false)
        try post([.text(letters)])
        try count()
    }

    private func count() throws {
        keys += 1
        if keys >= ReflexLimits.letters { throw Over(end: .refused(.limit)) }
    }

    private func post(_ events: [InputEvent], at place: CGPoint? = nil) throws {
        do {
            try checkIsAllowed()  // while they talk it waits in there, so what is around comes after it
            if let trouble = lookout?.refusal(at: place) {
                fence.trouble = trouble
                throw Over(end: .refused(trouble))
            }
            for event in events { try way.gate.post(event) }
        } catch let over as Over { throw over } catch is HandsStopped { throw Over(end: .stopped) } catch { throw Over(end: .broken("Error")) }
    }

    /// Whatever has the focus gets it, so a password field, a chat or a form ends the program.
    private func checkFocus(presses: Bool) throws {
        if let at = allowed[presses], clock.now() - at < Self.focusAge { return }
        let refused = way.keysRefused
        if let refusal = Self.answer(within: Self.patience, { await refused(presses) }) ?? nil { throw Over(end: .refused(refusal)) }
        allowed[presses] = clock.now()
    }

    /// Waits on this thread, which is the program's own, for something that Swift does elsewhere. Nil if it took too long.
    static func answer<Value: Sendable>(within seconds: Double, _ work: @escaping @Sendable () async -> Value) -> Value? {
        let box = AnswerBox<Value>(), done = DispatchSemaphore(value: 0)
        let task = Task.detached(priority: .userInitiated) {
            box.value = await work()
            done.signal()
        }
        if done.wait(timeout: .now() + seconds) == .timedOut { task.cancel() }
        return box.value
    }
}

private final class AnswerBox<Value: Sendable>: @unchecked Sendable {  // guarded by `lock`
    private let lock = NSLock()
    private var held: Value?
    var value: Value? {
        get { lock.withLock { held } }
        set { lock.withLock { held = newValue } }
    }
}

extension ReflexWay {
    /// The controls that are there now, for a thread that may wait.
    public func listNow(within seconds: Double) -> ElementList? { GateHands.answer(within: seconds, list) ?? nil }
}
