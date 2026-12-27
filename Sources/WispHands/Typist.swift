import WispHandsCore

/// Types a text and looks again and again at where it lands, because a window that opens in between would get the rest.
struct Typist<Desktop: AccessDesktop>: Sendable {
    typealias PauseInputMethod = @Sendable () async throws -> InputMethod.Resume?

    /// How long the focus may take to move on after Tab or Return. A text that was typed before that could end up in a
    /// password field.
    private static var focusMove: Duration { .milliseconds(100) }

    let probe: ScreenProbe<Desktop>
    let runner: InputRunner
    /// The app the text is meant for.
    let app: FrontApp?
    let pauseInputMethod: PauseInputMethod

    /// `target` has the focus already, or something in it. Without one the text goes to whatever has it.
    func type(_ text: String, in target: Desktop.Node? = nil, replacing: Bool = false) async throws {
        guard let resume = try await pauseInputMethod() else {
            return try await typeNow(text, in: target, replacing: replacing)
        }
        do {
            try await probe.sleep(InputMethod.switchTime)
            try await typeNow(text, in: target, replacing: replacing)
        } catch {
            try await resume()
            throw error
        }
        try await resume()
    }

    /// Where typed text would land right now. Nil when the app does not say. Throws when nothing may be typed there.
    func place() async throws -> ScreenProbe<Desktop>.Focus? {
        guard try await probe.isInFront(app) else { throw HandsFailure.noFocus }
        let focus = try await probe.focus()
        let isOrdinary = focus?.outline.kind?.isText == true
        if focus?.outline.isPassword == true || (probe.desktop.isTypingProtected && !isOrdinary) {
            throw HandsFailure.passwordField
        }
        return focus
    }

    private func typeNow(_ text: String, in target: Desktop.Node?, replacing: Bool) async throws {
        if let target {
            guard let focus = try await place(), try await probe.isInside(focus.node, target) else {
                throw HandsFailure.noFocus
            }
        }
        if replacing { try await runner.run(InputPlanner.replacing(with: text)) }
        var left: Desktop.Node?
        for stretch in InputPlanner.stretches(of: text) {
            if let node = left {
                _ = try await probe.waits(Self.focusMove) { try await probe.focus()?.node != node }
            }
            let focus = try await place()
            try await runner.run(stretch.steps)
            left = Self.mayMoveFocus(stretch.key, in: focus?.outline.kind) ? focus?.node : nil
        }
    }

    /// Return is a new line in a text area. Tab may go on to the next field even there, on web pages. In a table neither
    /// is worth the wait: the focus stays with the table.
    private static func mayMoveFocus(_ key: NamedKey?, in kind: ElementKind?) -> Bool {
        switch key {
        case .tab: return kind != nil && kind != .cell
        case .enter: return kind?.isOneLine == true
        default: return false
        }
    }
}
