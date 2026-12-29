import CoreGraphics
import Foundation
import WispHandsFakes
@testable import WispHandsCore

// Stand-ins for everything `HandsLoop` works with. None of them touches the Mac.

/// Notes what the parts were asked to do, in order.
final class CallLog: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [String] = []

    var all: [String] { lock.withLock { entries } }

    func add(_ entry: String) {
        lock.withLock { entries.append(entry) }
    }
}

final class RecordingPoster: EventPosting, @unchecked Sendable {
    struct Refused: Error, Equatable {}

    private let lock = NSLock()
    private var log: [InputEvent] = []
    private var places: [EventTarget] = []
    private let refuses: @Sendable (InputEvent) -> Bool

    init(refusing refuses: @escaping @Sendable (InputEvent) -> Bool = { _ in false }) {
        self.refuses = refuses
    }

    var events: [InputEvent] { lock.withLock { log } }
    var targets: [EventTarget] { lock.withLock { places } }

    func post(_ event: InputEvent) throws { try post(event, to: .screen) }

    func post(_ event: InputEvent, to target: EventTarget) throws {
        if refuses(event) { throw Refused() }
        lock.withLock {
            log.append(event)
            places.append(target)
        }
    }
}

/// Answers each turn with the next prepared reply, in pieces of the given size, and keeps the turns it was asked.
actor ScriptedBrain: HandsBrain {
    struct NothingLeft: Error {}

    private(set) var turns: [HandsTurn] = []
    private var replies: [String]
    private let pieceLength: Int

    init(_ replies: [String], pieceLength: Int = 7) {
        self.replies = replies
        self.pieceLength = pieceLength
    }

    func reply(to turn: HandsTurn) throws -> AsyncThrowingStream<String, Error> {
        turns.append(turn)
        guard !replies.isEmpty else { throw NothingLeft() }
        let characters = Array(replies.removeFirst())
        let pieces = stride(from: 0, to: characters.count, by: pieceLength).map {
            String(characters[$0..<min($0 + pieceLength, characters.count)])
        }
        return AsyncThrowingStream { continuation in
            pieces.forEach { continuation.yield($0) }
            continuation.finish()
        }
    }
}

struct FakePictures: PictureTaking {
    static let screen = ScreenFrame(
        number: 1, pixelWidth: 1600, pixelHeight: 1000, frame: CGRect(x: 0, y: 0, width: 1600, height: 1000)
    )

    let log: CallLog

    func pictures(of screen: Int?) -> [HandsPicture] {
        log.add("pictures \(screen.map(String.init) ?? "all")")
        return [HandsPicture(jpeg: Data([0xFF]), label: "The only screen", screen: Self.screen)]
    }
}

/// Lists fixed elements, and fails to aim at the ones it was told to.
struct FakeListing: ElementListing {
    let log: CallLog
    var list = ElementList(app: nil, elements: [])
    var context = ActionContext()
    var failures: [ElementID: HandsFailure] = [:]

    func begin() { log.add("begin listing") }

    func read() -> ElementList {
        log.add("read")
        return list
    }

    func aim(_ command: HandCommand, on screens: [ScreenFrame]) throws -> Aim {
        guard case let .click(target, _) = command else { return Aim(context: context) }
        switch target {
        case .named: throw HandsFailure.notThere
        case let .pixel(pixel):
            guard let point = screens.lazy.compactMap({ $0.point(of: pixel) }).first else { throw HandsFailure.offScreen }
            return Aim(point: point, context: context)
        case let .element(id):
            if let failure = failures[id] { throw failure }
            guard let element = list.elements.first(where: { $0.id == id }) else { throw HandsFailure.gone }
            return Aim(point: CGPoint(x: element.frame.midX, y: element.frame.midY), label: element.name, context: context)
        }
    }
}

struct FakeHands: HandsActing {
    let log: CallLog

    func perform(_ command: HandCommand, aim: Aim, through gate: InputGate) throws -> HandsEffect {
        try gate.check()
        log.add("perform \(command)")
        return .done
    }
}

struct InstantSettling: ScreenSettling {
    let log: CallLog

    func begin() { log.add("begin settling") }
    func settle(_ moment: SettleMoment) { log.add("settle \(moment)") }
    func end() { log.add("end settling") }
}

@MainActor
final class FakeWatcher: StopWatching {
    struct NotAllowed: Error {}

    var isAllowed = true
    private(set) var onStop: ((StopReason) -> Void)?

    func start(_ onStop: @escaping @MainActor (StopReason) -> Void) throws {
        guard isAllowed else { throw NotAllowed() }
        self.onStop = onStop
    }

    func stop() { onStop = nil }
}

@MainActor
final class FakeStage: HandsStage {
    var answer = true
    private(set) var heard = ""
    private(set) var questions: [RiskQuestion] = []
    private(set) var approached: [Aim] = []

    func hear(_ text: String) { heard += text }
    func replyEnded() { heard += "|" }
    func approach(_ aim: Aim, for command: HandCommand) async { approached.append(aim) }

    func confirm(_ question: RiskQuestion) async -> Bool {
        questions.append(question)
        return answer
    }
}

// MARK: - A made-up accessibility tree

struct FakeNode: AccessNode {
    /// Asking a password field for its details fails the test, as it would be a leak in the app.
    struct ReadPassword: Error {}

    let id: Int
    var role = "AXGroup"
    var subrole = ""
    var frame: CGRect? = CGRect(x: 0, y: 0, width: 10, height: 10)
    var children: [FakeNode] = []
    var title = ""
    var value: String?
    var isEnabled = true
    var isFocused = false
    var pressError: AccessError?

    static func == (one: FakeNode, other: FakeNode) -> Bool { one.id == other.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    func outline() -> NodeOutline<FakeNode> {
        NodeOutline(role: role, subrole: subrole, frame: frame, children: children)
    }

    func details() throws -> NodeDetails {
        guard !outline().isPassword else { throw ReadPassword() }
        return NodeDetails(title: title, value: value, isEnabled: isEnabled, isFocused: isFocused)
    }

    func parent() -> FakeNode? { nil }
    func press() throws { if let pressError { throw pressError } }
    func takeFocus() {}
}

struct FakeDesktop: AccessDesktop {
    var app: FrontApp? = FrontApp(name: "Notes", bundleID: "com.apple.Notes", window: "Groceries")
    var window: FakeNode?
    var menus: [FakeNode] = []
    var bar: FakeNode?
    var focus: FakeNode?
    var top: FakeNode?
    var isTypingProtected = false

    func frontApp() -> FrontApp? { app }
    func frontWindow() -> FakeNode? { window }
    func openMenus() -> [FakeNode] { menus }
    func menuBar() -> FakeNode? { bar }
    func focusedNode() -> FakeNode? { focus }
    func node(at point: CGPoint) -> FakeNode? { top }
}
