import CoreGraphics
import Foundation
@testable import LiveWatch
import LiveWatchCore
import LiveWatchFakes
import WispHandsCore

/// A Mac that can be looked at in both ways: as pixels, through a capture stream, and as controls, through accessibility. What
/// a click sets off is up to the test. Time only passes when the test says so.
///
/// Whoever holds the lock may take it again, because a click changes things while it is being posted.
final class MadeUpMac: @unchecked Sendable {
    typealias Act = @Sendable (MadeUpMac) -> Void

    /// Later ones lie on top of earlier ones.
    struct Thing: Sendable {
        let id: Int
        var role = "AXButton"
        var name = ""
        var frame: CGRect
        /// 0 is black. The name is written on it in dark letters.
        var shade = 0.9
        /// What it lies in. It goes along when that moves, and away with it.
        var parent: Int?
        /// Shows another picture all the time.
        var isVideo = false
        var act: Act?
    }

    struct Click: Sendable {
        /// Nil when there was nothing.
        let id: Int?
        let name: String
        let at: ContinuousClock.Instant
    }

    let clock: VirtualClock
    let capture: FakeScreens
    let app = "Browser"
    private let lock = NSRecursiveLock()
    private var connected: [LiveDisplay]
    private var things: [Thing] = []
    private var plans: [(at: ContinuousClock.Instant, act: Act)] = []
    private var log: [Click] = []
    private var drawn: [CGDirectDisplayID: (revision: Int, stream: ObjectIdentifier)] = [:]
    private var revision = 0
    private var event: ContinuousClock.Instant?
    /// Whether the person has something else in front of the window. Things without a parent that lie over it belong to that.
    var isBehind = false

    init(displays: [LiveDisplay], clock: VirtualClock) {
        connected = displays
        self.clock = clock
        capture = FakeScreens(displays: displays, clock: clock)
    }

    // MARK: - What is on it

    var displays: [LiveDisplay] { lock.withLock { connected } }
    /// What was clicked, in order.
    var clicks: [Click] { lock.withLock { log } }
    var clicked: [String] { clicks.map(\.name) }
    /// When an app last said through accessibility that something changed.
    var lastEvent: ContinuousClock.Instant? { lock.withLock { event } }
    var all: [Thing] { lock.withLock { things } }

    func thing(_ id: Int) -> Thing? { lock.withLock { things.first { $0.id == id } } }

    func add(_ new: Thing...) { change { $0 += new } }

    func remove(_ id: Int) {
        change { things in
            let inside = Self.inside(id, things)
            things.removeAll { inside.contains($0.id) }
        }
    }

    func change(_ id: Int, _ body: (inout Thing) -> Void) {
        change { things in
            guard let index = things.firstIndex(where: { $0.id == id }) else { return }
            body(&things[index])
        }
    }

    /// With everything in it.
    func move(_ id: Int, right: Double = 0, down: Double) {
        change { things in
            let inside = Self.inside(id, things)
            for index in things.indices where inside.contains(things[index].id) {
                things[index].frame = things[index].frame.offsetBy(dx: right, dy: down)
            }
        }
    }

    /// Happens at the first picture after that time.
    func after(_ time: Duration, _ act: @escaping Act) {
        lock.withLock { plans.append((clock.now + time, act)) }
    }

    /// Accessibility reports a change. Without this, only the pictures show it.
    func report() { lock.withLock { event = clock.now } }

    /// The displays there are now. Windows do not move by themselves here.
    func connect(_ displays: [LiveDisplay]) {
        lock.withLock {
            connected = displays
            revision += 1
        }
        capture.connect(displays)
        capture.tell(.displays)
    }

    private func change(_ body: (inout [Thing]) -> Void) {
        lock.withLock {
            body(&things)
            revision += 1
        }
    }

    private static func inside(_ id: Int, _ things: [Thing]) -> Set<Int> {
        things.reduce(into: [id]) { inside, thing in
            if let parent = thing.parent, inside.contains(parent) { inside.insert(thing.id) }
        }
    }

    // MARK: - Time and pictures

    /// One interval of the capture has passed: does what was planned, and sends what a real stream would.
    func tick() throws {
        let now = clock.now
        let due = lock.withLock {
            let due = plans.filter { $0.at <= now }
            plans.removeAll { $0.at <= now }
            return due
        }
        due.forEach { $0.act(self) }
        for display in displays {
            guard let stream = capture.capturing.last(where: { $0.display == display }) else { continue }
            guard needsPicture(display, stream) else {
                stream.send(.still(at: now))
                continue
            }
            stream.send(.picture(try MadeUpMacPicture.buffer(of: all, on: display, at: revision), at: now, row: 0))
        }
    }

    private func needsPicture(_ display: LiveDisplay, _ stream: FakeStream) -> Bool {
        lock.withLock {
            if things.contains(where: { $0.isVideo && display.frame.intersects($0.frame) }) { revision += 1 }
            let known = drawn[display.id]
            drawn[display.id] = (revision, ObjectIdentifier(stream))
            return known?.revision != revision || known?.stream != ObjectIdentifier(stream)
        }
    }
}

// MARK: - The mouse

extension MadeUpMac: EventPosting {
    func post(_ event: InputEvent) throws {
        guard case let .buttonUp(_, at, _) = event else { return }
        let thing: Thing? = lock.withLock {
            let isOnScreen = connected.contains { $0.frame.contains(at) }
            let thing = isOnScreen ? topmost(at: at) : nil
            log.append(Click(
                id: thing?.id, name: isOnScreen ? thing?.name ?? "nothing" : "off the desktop", at: clock.now
            ))
            return thing
        }
        thing?.act?(self)
    }

    /// Behind, a click is sent to the app of the task, whatever lies over its window.
    private func topmost(at point: CGPoint) -> Thing? { lock.withLock { things.last { $0.frame.contains(point) && isTheTasks($0) } } }
    func isTheTasks(_ thing: Thing) -> Bool { !isBehind || thing.parent != nil || thing.role == "AXWindow" }
}

// MARK: - Accessibility

struct MadeUpNode: AccessNode {
    let mac: MadeUpMac
    let id: Int

    static func == (one: MadeUpNode, other: MadeUpNode) -> Bool { one.id == other.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    private func thing() throws -> MadeUpMac.Thing {
        guard let thing = mac.thing(id) else { throw AccessError.gone }
        return thing
    }

    func outline() throws -> NodeOutline<MadeUpNode> {
        let thing = try thing()
        let children = mac.all.filter { $0.parent == id }.map { MadeUpNode(mac: mac, id: $0.id) }
        return NodeOutline(role: thing.role, frame: thing.frame, children: children)
    }

    func details() throws -> NodeDetails { NodeDetails(title: try thing().name) }
    func parent() throws -> MadeUpNode? { try thing().parent.map { MadeUpNode(mac: mac, id: $0) } }
    func press() throws { throw AccessError.unsupported }
    func takeFocus() throws { throw AccessError.unsupported }
}

extension MadeUpMac: AccessDesktop {
    var isTypingProtected: Bool { false }

    func frontApp() -> FrontApp? {
        let window = all.last { $0.role == "AXWindow" }
        return FrontApp(name: app, bundleID: "test.browser", window: window?.name ?? "", frame: window?.frame, windowNumber: 1, sight: sight())
    }

    func frontWindow() -> MadeUpNode? { all.last { $0.role == "AXWindow" }.map { MadeUpNode(mac: self, id: $0.id) } }
    func openMenus() -> [MadeUpNode] { [] }
    func menuBar() -> MadeUpNode? { nil }
    func focusedNode() -> MadeUpNode? { nil }
    func sight() -> Sight { isBehind ? .behind : .inFront }
    func node(at point: CGPoint) -> MadeUpNode? {
        all.last { $0.frame.contains(point) && isTheTasks($0) }.map { MadeUpNode(mac: self, id: $0.id) }
    }
    func screens() -> [CGRect] { displays.map(\.frame) }
}
