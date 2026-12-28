import Foundation
import WispHandsFakes
@testable import WispHandsCore

/// Three apps with a window each. The task works in Mail.
final class PlaceScene: ElementListing, HandsActing, @unchecked Sendable {
    private let lock = NSRecursiveLock()
    private let start = ContinuousClock.now
    private var time: Duration = .zero
    private var front: FrontApp?, came: Duration?
    private var focused: [Int32: Int] = [1: 10, 2: 20, 3: 30]
    private var place: FrontApp?
    private var left: [Int32: Duration] = [:]
    private var input: Duration?, change: Duration?
    private var returns: [Int32] = []

    init(front: FrontApp) { self.front = front }

    // What happens.

    func at(_ seconds: Double) { lock.withLock { time = .milliseconds(Int(seconds * 1000)) } }
    func types() { lock.withLock { input = time } }
    func clicks() { lock.withLock { (input, change) = (time, time) } }
    func names(_ window: Int, in app: FrontApp) { lock.withLock { focused[app.pid ?? 0] = window } }
    func bring(_ app: FrontApp?) {
        lock.withLock {
            if let old = front?.pid { left[old] = time }
            (front, came) = (app, time)
        }
    }

    /// As far as anybody knows.
    func came(at seconds: Double) { lock.withLock { came = .milliseconds(Int(seconds * 1000)) } }

    // What the loop sees of it.

    var now: ContinuousClock.Instant { lock.withLock { start + time } }
    var gaveBack: [Int32] { lock.withLock { returns } }
    var frontPid: Int32? { lock.withLock { front?.pid } }
    var person: Person {
        let since = { @Sendable [self] (moment: Duration?) in moment.map { time - $0 } ?? .seconds(1_000_000) }
        return Person(
            quiet: { .zero }, sinceInput: { [self] in lock.withLock { since(input) } }, sinceScroll: { .seconds(1_000_000) },
            sinceSwitch: { [self] in lock.withLock { since(change) } }, clipboard: { 0 }
        )
    }

    func begin() {}
    func read() async -> ElementList { ElementList(app: await workplace(), elements: []) }
    func aim(_ command: HandCommand, on screens: [ScreenFrame]) -> Aim { Aim() }
    func perform(_ command: HandCommand, aim: Aim, through gate: InputGate) -> HandsEffect { .done }
    func giveFront(to app: FrontApp) {
        lock.withLock { returns += [app.pid ?? 0] }
        bring(app)
    }

    // Async, or a call from here would get the protocol's own version.
    func inFront() async -> FrontApp? {
        lock.withLock { front.map { FrontApp(name: $0.name, bundleID: $0.bundleID, pid: $0.pid, since: came.map { start + $0 }) } }
    }
    func workplace() async -> FrontApp? { lock.withLock { place } }
    func work(in app: FrontApp?) async {
        lock.withLock {
            place = app.map { app in
                FrontApp(name: app.name, bundleID: app.bundleID, pid: app.pid, windowNumber: app.windowNumber ?? focused[app.pid ?? 0])
            }
        }
    }
    func sight() async -> Sight {
        lock.withLock { front?.pid == place?.pid && focused[place?.pid ?? 0] == place?.windowNumber ? .inFront : .behind }
    }
    func namedWindow() async -> Int? { lock.withLock { focused[place?.pid ?? 0] } }
    func hasVisited(since moment: ContinuousClock.Instant) async -> Bool {
        lock.withLock { front?.pid == place?.pid || left[place?.pid ?? 0].map { start + $0 >= moment } ?? false }
    }
}
