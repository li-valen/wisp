import Foundation
import CoreGraphics
import WispHandsCore

/// What elements offer by themselves, for what would otherwise take the person's mouse.
extension BehindHands {
    /// How long a field or slider may take to say what it holds.
    private static var holding: Duration { .milliseconds(300) }
    private static var opening: Duration { HandsTiming.menu }
    /// A row of the Finder leaves it to the icon in it.
    private static var parts: Int { 12 }

    // MARK: - Double and right clicks

    func opens(_ node: Node) async throws {
        guard let thing = try await offering(.open, node) else { throw NeedsHands() }
        try await checkIsNotTheirApp()
        if unmoved.has(step.aim.context) { throw NeedsHands() }
        try await sees(step.aim.context) { try thing.does(.open, through: step.gate) }
    }

    /// Its menu has the keyboard for as long as it is open, so it waits until their hands rest, and goes as soon as they do something again. On another desktop
    /// it would come up over theirs.
    func showsMenu(_ node: Node) async throws {
        guard sight == .behind, try await !isTheirApp() else { throw HandsFailure.onlyInFront }
        guard step.mayTakeFront, menus.mayOpen else { throw NeedsHands() }
        guard try node.does(.showMenu, through: step.gate) else { throw HandsFailure.onlyInFront }
        var opened: Node?
        _ = try await probe.waits(Self.opening) {
            opened = try await probe.answer(node.shownMenu)
            return opened != nil
        }
        guard let opened else { throw HandsFailure.unseen }
        menus.closes(opened)
        // Of a table only the rows are listed, so Claude would not see its menu.
        guard try await probe.answer(node.outline).children.contains(opened) else {
            menus.close()
            throw HandsFailure.onlyInFront
        }
    }

    /// The thing itself or something in it. Asking changes nothing.
    private func offering(_ action: AccessAction, _ node: Node) async throws -> Node? {
        var waiting = [node]
        for _ in 0..<Self.parts {
            guard let next = waiting.first else { return nil }
            if try await probe.answer({ try next.offers(action) }) { return next }
            waiting = Array(waiting.dropFirst()) + (try await probe.answer(next.outline).children)
        }
        return nil
    }

    // MARK: - Text on another desktop

    /// Keys do not get to a window on another desktop as long as its app names another one. A field takes a text all the same, in the place of what is selected.
    func fills(_ text: String, in field: Control) async throws {
        let (node, outline) = field, isOneLine = outline.kind?.isOneLine == true, endsWithReturn = text.last?.isNewline == true
        let words = isOneLine && endsWithReturn ? String(text.dropLast()) : text
        // A page hears nothing of a text that no key has typed.
        guard !isOneLine || !words.contains(where: { $0.isNewline || $0 == "\t" }), try await !probe.isInPage(node) else { throw NeedsHands() }
        let confirms = isOneLine && endsWithReturn
        if confirms, try await !probe.answer({ try node.offers(.confirm) }) { throw NeedsHands() }
        // Only a field with the focus tells its app that something was written.
        guard try await probe.takesFocus(node, through: step.gate) else { throw NeedsHands() }
        let before = try await probe.answer(node.details).value ?? ""
        if isOneLine, try await !probe.waits(Self.holding, until: { try await probe.answer(node.selectAll) }) { throw NeedsHands() }
        try step.gate.check()
        do { try node.replaceSelection(with: words) } catch let error as AccessError where ![.gone, .notAllowed, .busy].contains(error) { throw NeedsHands() }
        try await checkHolds(words, node, before: before, isOneLine)
        guard confirms else { return }
        do { try await sees(step.aim.context, node: node) { try node.does(.confirm, through: step.gate) } } catch is NeedsHands {
            throw HandsFailure.interrupted  // the text is there already, and must not come twice
        }
    }

    private func checkHolds(_ words: String, _ node: Node, before: String, _ isOneLine: Bool) async throws {
        var now = before
        let isThere = try await probe.waits(Self.holding) {
            now = try await probe.answer(node.details).value ?? ""
            return isOneLine ? now == words : words.isEmpty || now != before
        }
        if !isThere { throw now == before ? NeedsHands() : HandsFailure.unseen }
    }
}

extension AccessNode {
    func offers(_ action: AccessAction) throws -> Bool { try offered().contains(action) }
}

/// Menus that Wisp has opened with a right click, while the person does something else. One of them has their keyboard, so it does not stay open.
final class OpenedMenus: @unchecked Sendable {  // `watch` is guarded by `lock`
    private static let longest: Duration = .seconds(10), betweenLooks: Duration = .milliseconds(10)

    private let mac: LoanMac
    private let lock = NSLock()
    private var watch: Task<Void, Never>?

    init(_ mac: LoanMac) { self.mac = mac }

    var mayOpen: Bool { mac.canLend }

    /// As soon as they press or click something, and after ten seconds.
    func closes(_ menu: some AccessNode) {
        let begin = ContinuousClock.now
        let next = Task { [mac] in
            while begin.duration(to: .now) < Self.longest, mac.sinceInput() > begin.duration(to: .now), !Task.isCancelled {
                do { try await Task.sleep(for: Self.betweenLooks) } catch { break }
            }
            do { try menu.dismiss() } catch {
                // Something was chosen from it, or it has closed by itself.
            }
        }
        lock.withLock {
            watch?.cancel()
            watch = next
        }
    }

    /// The task is over.
    func close() { lock.withLock { watch?.cancel() } }
}
