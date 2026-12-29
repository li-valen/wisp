import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

// A made-up Mac for `MacHands`: it reacts to what is posted, as a real one would. Used by one step at a time.

final class HandsTestNode: AccessNode, @unchecked Sendable {
    let role: String
    let subrole: String
    let title: String
    let frame: CGRect
    let children: [HandsTestNode]
    var isEnabled = true
    var onPress: () throws -> Void = { throw AccessError.unsupported }
    var onTakeFocus: () throws -> Void = { throw AccessError.unsupported }
    /// Of the shortcut of a menu item.
    var letter: String?
    /// For a page.
    var canBeEdited = false
    private(set) var presses = 0
    private(set) var wasAskedForDetails = false
    private weak var container: HandsTestNode?

    init(_ role: String, _ title: String = "", subrole: String = "", frame: CGRect = .zero, children: [HandsTestNode] = []) {
        self.role = role
        self.subrole = subrole
        self.title = title
        self.frame = frame
        self.children = children
        children.forEach { $0.container = self }
    }

    static func == (one: HandsTestNode, other: HandsTestNode) -> Bool { one === other }
    func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }

    func outline() -> NodeOutline<HandsTestNode> {
        NodeOutline(role: role, subrole: subrole, frame: frame, children: children)
    }

    func details() -> NodeDetails {
        wasAskedForDetails = true
        return NodeDetails(title: title, isEnabled: isEnabled)
    }

    func parent() -> HandsTestNode? { container }

    func press() throws {
        presses += 1
        try onPress()
    }

    func takeFocus() throws { try onTakeFocus() }
    func shortcutLetter() -> String? { letter }
    func isEditable() -> Bool { canBeEdited }
}

final class HandsTestDesktop: AccessDesktop, @unchecked Sendable {
    static let notes = FrontApp(name: "Notes", bundleID: "com.apple.Notes", window: "Groceries")

    var app: FrontApp? = HandsTestDesktop.notes
    var focus: HandsTestNode?
    var top: HandsTestNode?
    /// Goes before `top` where it knows something.
    var topAt: (CGPoint) -> HandsTestNode? = { _ in nil }
    var bar: HandsTestNode?
    var window: HandsTestNode?
    var isTypingProtected = false
    /// Whose window is on top everywhere. This one is a process that shows the questions of macOS.
    var owner: Int32?
    static let asking: Int32 = 99
    /// How often the app is too busy to say where the focus is.
    var busyAnswers = 0

    func frontApp() -> FrontApp? { app }
    func frontWindow() -> HandsTestNode? { window }
    func openMenus() -> [HandsTestNode] { [] }
    func menuBar() -> HandsTestNode? { bar }
    func node(at point: CGPoint) -> HandsTestNode? { topAt(point) ?? top }
    func windowOwners() -> WindowOwners? { owner.map { owner in WindowOwners { _ in owner } } }
    func bundleID(of process: Int32) -> String? { process == Self.asking ? "com.apple.UserNotificationCenter" : nil }

    func focusedNode() throws -> HandsTestNode? {
        guard busyAnswers == 0 else {
            busyAnswers -= 1
            throw AccessError.busy
        }
        return focus
    }
}

final class HandsTestPoster: EventPosting, @unchecked Sendable {
    private(set) var events: [InputEvent] = []
    var onPost: (InputEvent) throws -> Void = { _ in }

    func post(_ event: InputEvent) throws {
        events.append(event)
        try onPost(event)
    }

    var text: String { events.map { if case let .text(text) = $0 { return text } else { return "" } }.joined() }
    var pressed: [KeyChord] { events.compactMap { if case let .keyDown(chord) = $0 { return chord } else { return nil } } }
}

extension AppOpening {
    func isInFront(_ request: OpenRequest) async -> Bool { false }
    func openAhead(_ address: String, mayBeSeen: Bool) async {}
}

final class HandsTestApps: AppOpening, @unchecked Sendable {
    private(set) var opened: [OpenRequest] = []
    private(set) var focused: [String] = []

    func open(_ request: OpenRequest, mayComeForward: Bool, through gate: InputGate) -> HandsEffect {
        opened.append(request)
        return .done
    }

    func focus(_ name: String, mayComeForward: Bool, through gate: InputGate) -> HandsEffect {
        focused.append(name)
        return .done
    }
}

/// One step on that Mac.
final class HandsTestBench: @unchecked Sendable {
    static let point = CGPoint(x: 50, y: 60)

    let desktop = HandsTestDesktop()
    let poster = HandsTestPoster()
    let apps = HandsTestApps()
    private(set) lazy var gate = InputGate(poster: poster)
    var nodes: [Int: HandsTestNode] = [:]
    /// Runs in place of every pause.
    var onSleep: () throws -> Void = {}
    /// Notes when an input method goes off and on. Nil when none is on.
    var inputMethod: CallNotes?

    func perform(
        _ command: HandCommand, kind: ElementKind? = nil, name: String = "", point: CGPoint? = HandsTestBench.point
    ) async throws {
        let hands = MacHands(
            desktop: desktop, node: { self.nodes[$0.number] }, apps: apps,
            pauseInputMethod: {
                guard let notes = self.inputMethod else { return nil }
                notes.all.append("off")
                return { notes.all.append("on") }
            }, sleep: { _ in try self.onSleep() }
        )
        let context = ActionContext(app: HandsTestDesktop.notes, kind: kind, name: name)
        _ = try await hands.perform(command, aim: Aim(point: point, end: CGPoint(x: 90, y: 60), context: context), through: gate)
    }

    /// Expects the step to fail like this and gives back what was posted.
    @discardableResult
    func assertFails<Failure: Error & Equatable>(
        _ command: HandCommand, kind: ElementKind? = nil, name: String = "", point: CGPoint? = HandsTestBench.point,
        _ expected: Failure,
        file: StaticString = #filePath, line: UInt = #line
    ) async -> [InputEvent] {
        do {
            try await perform(command, kind: kind, name: name, point: point)
            XCTFail("the step did not fail", file: file, line: line)
        } catch { XCTAssertEqual(error as? Failure, expected, "\(error)", file: file, line: line) }
        return poster.events
    }
}

final class CallNotes: @unchecked Sendable {
    var all: [String] = []
}
