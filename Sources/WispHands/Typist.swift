import CoreGraphics
import WispHandsCore

/// Types a text and looks again and again at where it lands, because a window that opens in between would get the rest.
struct Typist<Desktop: AccessDesktop>: Sendable {
    typealias PauseInputMethod = @Sendable () async throws -> InputMethod.Resume?
    typealias Focus = ScreenProbe<Desktop>.Focus

    /// How long the focus may take to move on after Tab or Return. A text that was typed before that could end up in a
    /// password field.
    private static var focusMove: Duration { .milliseconds(100) }
    /// How long an app may take to show the new line.
    private static var newLine: Duration { .milliseconds(300) }

    let keys: KeyWay<Desktop>
    let pauseInputMethod: PauseInputMethod
    private var probe: ScreenProbe<Desktop> { keys.probe }

    init(keys: KeyWay<Desktop>, pauseInputMethod: @escaping PauseInputMethod) {
        self.keys = keys
        self.pauseInputMethod = pauseInputMethod
    }

    /// `target` has the focus already, or something in it. Without one the text goes to whatever has it. `afterWords` runs once the first letters are
    /// out, before any Return or Tab.
    func type(
        _ text: String, in target: Desktop.Node? = nil, replacing: Bool = false, afterWords: () async throws -> Void = {}
    ) async throws {
        try await withoutInputMethod { try await typeNow(text, in: target, replacing: replacing, afterWords: afterWords) }
    }

    /// An input method would take the letters for its own. It is on or off for the whole Mac, so it stays on while the person may be using it:
    /// what is sent to one app does not go through it.
    func withoutInputMethod(_ work: () async throws -> Void) async throws {
        guard keys.isToScreen else { return try await work() }
        guard let resume = try await pauseInputMethod() else { return try await work() }
        do {
            try await probe.sleep(InputMethod.switchTime)
            try await work()
        } catch {
            try await resume()
            throw error
        }
        try await resume()
    }

    /// Where a key would land right now. Nil when the app does not say. Throws when nothing may be typed there.
    func place() async throws -> Focus? {
        try await keys.check()
        let focus = try await probe.focus()
        let isOrdinary = focus?.outline.kind?.isText == true
        if focus?.outline.isPassword == true || (probe.desktop.isTypingProtected && !isOrdinary) {
            throw HandsFailure.passwordField
        }
        return focus
    }

    // MARK: - Fields

    /// Where a text would land. On a page, a row or a button letters are shortcuts: in Gmail "e" archives and "#" deletes.
    /// After a click on "Reply" the field may need a moment to get the focus, so this waits for it.
    private func field() async throws -> Focus? {
        let first = try await place()
        guard let first, try await !takesText(first) else { return first }
        var field: Focus?
        _ = try await probe.waits(HandsTiming.field) {
            guard let focus = try await place(), try await takesText(focus) else { return false }
            field = focus
            return true
        }
        guard let field else { throw HandsFailure.noFocus }
        return field
    }

    /// Also true for what the list has no word for, such as a table, where typing begins to edit, or a game. Not on a page: there a box
    /// around a mail or a list can have the focus, and letters are shortcuts, unless it can be edited.
    private func takesText(_ focus: Focus) async throws -> Bool {
        if let kind = focus.outline.kind { return kind.mayHoldText }
        if try await probe.answer(focus.node.isEditable) { return true }
        return try await !probe.isInPage(focus.node)
    }

    // MARK: - Typing

    private func typeNow(
        _ text: String, in target: Desktop.Node?, replacing: Bool, afterWords: () async throws -> Void
    ) async throws {
        /// What has to have the focus still. Nil when the app does not say, and when a key may have moved it on.
        var held: Focus?
        if let target {
            guard let focus = try await place(), try await probe.isInside(focus.node, target) else {
                throw HandsFailure.noFocus
            }
            held = focus
        }
        if replacing { try await keys.replace(in: target, with: text) }
        let stretches = InputPlanner.stretches(of: text), firstLine = stretches.firstIndex(where: \.isLine)
        for (index, stretch) in stretches.enumerated() {
            try await keys.gate.waitsForRest()
            let focus: Focus?
            if let before = held {
                guard try await isStill(before, in: target) else { throw index > 0 ? HandsFailure.focusLeft : .noFocus }
                focus = before
            } else {
                // Return and Tab may also press a button or lead away from it.
                focus = stretch.key == nil ? try await field() : try await place()
            }
            let written = index == firstLine ? try await words(in: focus) : ""
            try await keys.press(stretch)
            if !written.isEmpty { try await checkIsStillThere(written, in: focus) }
            if index == 0, stretch.key == nil { try await afterWords() }
            held = Self.keepsFocus(stretch.key, in: focus?.outline.kind) ? focus : nil
            // After the last Tab as well: the next step has to see where it has led.
            let matters = index < stretches.count - 1 || stretch.key == .tab
            if matters, let focus, Self.movesFocus(stretch.key, in: focus.outline.kind) { try await waitToLeave(focus) }
        }
    }

    // MARK: - A new line in a chat

    /// What stands in the box by now. Empty if the app does not say.
    private func words(in box: Focus?) async throws -> String {
        guard let box else { return "" }
        var words = ""
        _ = try await probe.waits(Self.newLine) {
            try await probe.answer(probe.desktop.refresh)
            do { words = try await probe.answer(box.node.details).value ?? "" } catch AccessError.gone { return true }
            return !words.allSatisfy(\.isWhitespace)
        }
        return words.allSatisfy(\.isWhitespace) ? "" : words
    }

    /// Which key only begins a new line differs from app to app. If it has sent what was there, no other line goes after it.
    private func checkIsStillThere(_ written: String, in box: Focus?) async throws {
        guard let box else { return }
        var now = written
        _ = try await probe.waits(Self.newLine) {
            try await probe.answer(probe.desktop.refresh)
            do { now = try await probe.answer(box.node.details).value ?? written } catch AccessError.gone { return true }
            return now != written
        }
        if now.allSatisfy(\.isWhitespace) { throw HandsFailure.sentTooEarly }
    }

    /// Whether the focus is still where the text has gone so far, and not in a chat window that has just opened. A page may
    /// draw the same field anew. While a field shows suggestions, the app may name one of them, and the letters still go to
    /// the field.
    private func isStill(_ before: Focus, in target: Desktop.Node?) async throws -> Bool {
        try await probe.waits(Self.focusMove) {
            guard let focus = try await place() else { return false }
            if focus.node == before.node { return true }
            if let target, try await probe.isInside(focus.node, target) { return true }
            switch focus.outline.kind {
            case .item?: return true
            case nil: if try await takesText(focus) { return true }
            case .row?, .cell?: if try await !probe.isInPage(focus.node) { return true }
            case let kind?: return kind.isText && focus.outline.frame?.origin == before.outline.frame?.origin
            }
            return try await showsSuggestion(for: before)
        }
    }

    /// Whether the field says that it still has the focus, although the app names something else: then that is one of its suggestions. A list
    /// of mails that has taken the focus is not.
    private func showsSuggestion(for field: Focus) async throws -> Bool {
        do { return try await probe.answer(field.node.details).isFocused } catch AccessError.gone { return false }
    }

    private func waitToLeave(_ focus: Focus) async throws {
        _ = try await probe.waits(Self.focusMove) { try await probe.focus()?.node != focus.node }
    }

    /// Return is a new line in a text area. Tab may go on to the next field even there, on web pages.
    private static func keepsFocus(_ key: NamedKey?, in kind: ElementKind?) -> Bool {
        key == nil || key == .enter && kind == .area
    }

    /// In a table neither is worth the wait: the focus stays with the table.
    private static func movesFocus(_ key: NamedKey?, in kind: ElementKind?) -> Bool {
        switch key {
        case .tab: return kind != nil && kind != .cell
        case .enter: return kind?.isOneLine == true
        default: return false
        }
    }
}

extension ElementKind {
    /// Whether typing there puts in a text. In a cell it begins to edit.
    var mayHoldText: Bool { isText || self == .cell }
}
