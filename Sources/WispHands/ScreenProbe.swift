import CoreGraphics
import WispHandsCore

/// What a step has to know about the screen right before it acts. An app that is busy, as it often is after a click or while
/// it takes in text, is asked again.
struct ScreenProbe<Desktop: AccessDesktop>: Sendable {
    typealias Node = Desktop.Node

    struct Focus: Sendable {
        let node: Node
        let outline: NodeOutline<Node>
    }

    private static var questions: Int { 8 }
    private static var betweenQuestions: Duration { .milliseconds(50) }
    private static var betweenLooks: Duration { .milliseconds(10) }
    /// How long the app in front may take to get the keyboard back.
    private static var keyboardTime: Duration { .milliseconds(200) }
    /// Web pages nest deeply.
    private static var ancestors: Int { 60 }

    let desktop: Desktop
    let sleep: InputRunner.Sleep

    /// Only for reading. What acts, such as a press, must not be done a second time.
    func answer<Value>(_ question: () throws -> Value) async throws -> Value {
        for _ in 0..<Self.questions {
            do { return try question() } catch AccessError.busy { try await sleep(Self.betweenQuestions) }
        }
        throw HandsFailure.notAnswering
    }

    /// Whether this is still the app of the task, and its window the one in front. Never true while Wisp is.
    func isInFront(_ app: FrontApp?) async throws -> Bool {
        guard let front = try await answer(desktop.frontApp), front.sight == .inFront else { return false }
        return app?.isSame(as: front) ?? true
    }

    /// Waits a moment until no window of Wisp's own has the keyboard, as its panel does. Throws if one keeps it: a key would do something
    /// there, and count as done.
    func getsKeyboard() async throws {
        let isFree = try await waits(Self.keyboardTime) { try await !answer(desktop.isKeyboardTaken) }
        if !isFree { throw HandsFailure.noFocus }
    }

    /// Where the keyboard focus is. Nil when the app does not say.
    func focus() async throws -> Focus? {
        try await answer {
            do {
                guard let node = try desktop.focusedNode() else { return nil }
                return Focus(node: node, outline: try node.outline())
            } catch AccessError.unsupported {
                return nil
            } catch AccessError.gone {
                throw AccessError.busy  // it moved on while it was read, so ask again
            }
        }
    }

    /// Whether it is a part of a web page.
    func isInPage(_ node: Node) async throws -> Bool {
        var current: Node? = node
        for _ in 0..<Self.ancestors {
            guard let here = current else { return false }
            let role = try await answer(here.outline).role
            if role == "AXWebArea" { return true }
            if role == "AXWindow" { return false }
            current = try await answer(here.parent)
        }
        return true  // nothing else is that deep
    }

    /// Whether `node` is `container` or somewhere inside it.
    func isInside(_ node: Node, _ container: Node) async throws -> Bool {
        var current: Node? = node
        for _ in 0..<Self.ancestors {
            guard let here = current else { return false }
            if here == container { return true }
            current = try await answer(here.parent)
        }
        return false
    }

    func isCovered(_ node: Node, at point: CGPoint) async throws -> Bool {
        try await cover(of: node, at: point) != nil
    }

    /// Something else that is on top of it there. A text inside a button or the window around it is not something else.
    func cover(of node: Node, at point: CGPoint) async throws -> Node? {
        guard let top = try await answer({ try desktop.node(at: point) }) else { return nil }
        if try await isInside(top, node) { return nil }
        return try await isInside(node, top) ? nil : top
    }

    /// The outermost thing around it that the app names.
    func root(of node: Node) async throws -> Node {
        var root = node
        for _ in 0..<Self.ancestors {
            guard let next = try await answer(root.parent) else { return root }
            root = next
        }
        return root
    }

    /// Looks every 10 ms. False when it did not happen within `limit`.
    func waits(_ limit: Duration, until isTrue: () async throws -> Bool) async throws -> Bool {
        for _ in 0..<Int(limit / Self.betweenLooks) {
            if try await isTrue() { return true }
            try await sleep(Self.betweenLooks)
        }
        return try await isTrue()
    }
}
