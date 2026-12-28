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

    typealias Control = (node: Node, outline: NodeOutline<Node>)

    /// How long a field may take to get the focus. Web pages answer from another process.
    static var focusTime: Duration { .milliseconds(200) }
    private static var questions: Int { 8 }
    private static var betweenQuestions: Duration { .milliseconds(50) }
    private static var betweenLooks: Duration { .milliseconds(10) }
    /// How long the app in front may take to get the keyboard back.
    private static var keyboardTime: Duration { .milliseconds(200) }
    /// Web pages nest deeply.
    private static var ancestors: Int { 60 }
    /// How far up from a place the control is looked for.
    private static var levelsToControl: Int { 8 }

    let desktop: Desktop
    let sleep: InputRunner.Sleep

    func with(_ sleep: @escaping InputRunner.Sleep) -> ScreenProbe { ScreenProbe(desktop: desktop, sleep: sleep) }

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

    /// Waits a moment until no window of Wisp's own has the keyboard, as its panel does. False if one keeps it.
    func isKeyboardFree() async throws -> Bool {
        try await waits(Self.keyboardTime) { try await !answer(desktop.isKeyboardTaken) }
    }

    /// Throws if a window of Wisp's own keeps the keyboard: a key would do something there, and count as done.
    func getsKeyboard() async throws {
        if try await !isKeyboardFree() { throw HandsFailure.noFocus }
    }

    /// Its outline, if it is not dimmed. A password field is not asked.
    func usable(_ node: Node) async throws -> NodeOutline<Node> {
        let outline = try await answer(node.outline)
        if outline.isPassword { return outline }
        guard try await answer(node.details).isEnabled else { throw HandsFailure.dimmed }
        return outline
    }

    /// Gives it the focus without the mouse, because a click also moves the cursor in the text. False if it did not come.
    func takesFocus(_ node: Node, through gate: InputGate) async throws -> Bool {
        if try await hasFocus(node) { return true }
        try gate.check()
        do {
            try node.takeFocus()
        } catch AccessError.busy {
            // It may come all the same, so look.
        } catch AccessError.unsupported, AccessError.other {
            return false
        }
        return try await getsFocus(node)
    }

    func getsFocus(_ node: Node) async throws -> Bool {
        try await waits(Self.focusTime) { try await hasFocus(node) }
    }

    private func hasFocus(_ node: Node) async throws -> Bool {
        guard let focus = try await focus() else { return false }
        return try await isInside(focus.node, node)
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
        do { return try await page(around: node) != nil } catch is TooDeep { return true }  // nothing else is that deep
    }

    private struct TooDeep: Error {}

    /// The web page that it is a part of. Pages can hold others, and then it is the innermost.
    func page(around node: Node) async throws -> NodeOutline<Node>? {
        var current: Node? = node
        for _ in 0..<Self.ancestors {
            guard let here = current else { return nil }
            let outline = try await answer(here.outline)
            if outline.role == "AXWebArea" { return outline }
            if outline.role == "AXWindow" { return nil }
            current = try await answer(here.parent)
        }
        throw TooDeep()
    }

    /// The control that lies there or the nearest one around it, never past the page, and what was passed on the way.
    func control(around hit: Node) async throws -> (Control?, path: [Node]) {
        var path: [Node] = [], next: Node? = hit
        while let node = next, path.count < Self.levelsToControl {
            let outline = try await answer(node.outline)
            if ["AXWebArea", "AXWindow"].contains(outline.role) { break }
            if outline.kind != nil { return ((node, try await usable(node)), path) }
            path.append(node)
            next = try await answer(node.parent)
        }
        return (nil, path)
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
