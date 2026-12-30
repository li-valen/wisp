import CoreGraphics

extension ElementReader {
    typealias Looks = NodeLooks<Node>

    /// Reads the target afresh. An element that now has another name, kind or neighbour counts as gone: apps use the same
    /// element for the next row of a list or the next step of a form. What cannot be found out about a pixel is left empty,
    /// because apps without an accessibility tree can only be used that way. An app that is busy, as it often is after a
    /// click, is asked again a few times.
    public func aim(_ command: HandCommand, on screens: [ScreenFrame]) async throws -> Aim {
        await wake()
        for _ in 1..<AimLimits.tries {
            do { return try aimed(command, on: screens, canAskAgain: true) } catch AccessError.busy {
                try await Task.sleep(for: AimLimits.betweenTries)
            } catch { throw Self.failure(error) }
        }
        do { return try aimed(command, on: screens, canAskAgain: false) } catch { throw Self.failure(error) }
    }

    private static func failure(_ error: any Error) -> any Error {
        switch error {
        case let error as AccessError: return failure(error)
        case is Looks.Spent: return HandsFailure.system("too much there to be sure what it is")
        default: return error
        }
    }

    private func aimed(_ command: HandCommand, on screens: [ScreenFrame], canAskAgain: Bool) throws -> Aim {
        let known = knownParents()
        let looks = looksForAim(parents: known?.parents ?? [:])
        // Should one of the parents be gone, the next try asks for all of them again.
        parents = nil
        let aim = try aim(command, on: screens, canAskAgain: canAskAgain, looks)
        parents = known ?? (looks.parents, now())
        return aim
    }

    private func aim(_ command: HandCommand, on screens: [ScreenFrame], canAskAgain: Bool, _ looks: Looks) throws -> Aim {
        let spot = { (target: HandTarget, mayBeDimmed: Bool) in
            try self.spot(target, screens, mayBeDimmed: mayBeDimmed, canAskAgain: canAskAgain, looks)
        }
        switch command {
        case .click(let target, _):
            return try at(spot(target, false), command, looks)
        case .type(let text, let target?):
            let spot = try spot(target, false)
            guard spot.facts?.kind != .password else { throw HandsFailure.passwordField }
            // What a Return does there is judged as if it had the focus already.
            return try at(spot, command, looks, isFocus: text.first?.isNewline == true)
        case .type(_, nil), .key:
            return try atFocus(command, looks)
        case .drag(let from, let to):
            let start = try at(spot(from, true), command, looks)
            let end = try spot(to, true)
            try checkIsNoQuestion(end, command)
            try checkIsInWindow(end.point, of: start.context.app, command)
            return Aim(point: start.point, end: end.point, label: start.label, context: start.context)
        case .scroll(_, _, let target?):
            return try at(spot(target, true), command, looks)
        case .scroll(_, _, nil):
            return try atWindow(screens)
        case .menu(let path):
            return try atMenu(path)
        case .open(let name), .focus(let name):
            return Aim(label: Self.label(name))
        case .wait, .done:
            return Aim()
        }
    }

    // MARK: - Places

    /// A place on the screen and what is there.
    struct Spot {
        let point: CGPoint
        let node: Node?
        let facts: ElementFacts?
        let name: String
        /// Whose element it is, if it is one of the list.
        var owner: FrontApp?
        /// The process whose window is on top there. Only for a pixel.
        var top: Int32?
        /// Whether it is something to press that says nothing about itself.
        var isUnnamed = false
    }

    private func spot(
        _ target: HandTarget, _ screens: [ScreenFrame], mayBeDimmed: Bool, canAskAgain: Bool, _ looks: Looks
    ) throws -> Spot {
        switch target {
        case .pixel(let pixel):
            guard let point = screens.lazy.compactMap({ $0.point(of: pixel) }).first else { throw HandsFailure.offScreen }
            let top = try checkOwner(at: point)
            var spot = try spot(at: point, canAskAgain: canAskAgain, looks)
            spot.top = top
            return spot
        case .named: throw HandsFailure.notThere  // it gets its number first
        case .element(let id):
            readBeside(id, looksForAim())
            guard let listed = memory.listed[id] else { throw HandsFailure.gone }
            let outline = try looks.outline(of: listed.node)
            guard outline.kind == listed.kind else { throw HandsFailure.gone }
            let facts = try looks.facts(of: listed.node, kind: listed.kind)
            guard try isStill(listed, facts, looks) else { throw HandsFailure.gone }
            guard mayBeDimmed || !facts.states.contains(.dimmed) else { throw HandsFailure.dimmed }
            guard let frame = outline.solidFrame, let part = try visiblePart(of: frame, around: listed.node, looks),
                  let seen = ScreenPart.of(part, on: screens.map(\.frame)) else { throw HandsFailure.offScreen }
            let middle = CGPoint(x: seen.midX, y: seen.midY)
            return Spot(
                point: middle, node: listed.node, facts: facts, name: facts.name, owner: listed.app, isUnnamed: !facts.name.hasLetters
            )
        }
    }

    /// A call or a notification can come up over what Claude saw, and would get the click.
    /// Returns whose window is on top there now.
    private func checkOwner(at point: CGPoint) throws -> Int32? {
        guard let now = desktop.windowOwners() else { return nil }
        // Behind, there is always something over it, and only the window of the task is asked.
        // What the last question has seen is nothing to a short command.
        if !ShortDoing.isOn, let then = memory.windows, then.owner(point) != now.owner(point), try desktop.sight() == .inFront { throw HandsFailure.gone }
        return now.owner(point)
    }

    /// Whether the element is still the one that was listed, and not used again for something else.
    private func isStill(_ listed: ElementMemory<Node>.Listed, _ facts: ElementFacts, _ looks: Looks) throws -> Bool {
        if listed.kind.keepsItsName || listed.isNameFixed, facts.name != listed.name { return false }
        guard let beside = listed.beside else { return true }
        return try looks.textBeside(listed.node) == beside
    }

    /// The control at the place or the nearest one around it.
    private func spot(at point: CGPoint, canAskAgain: Bool, _ looks: Looks) throws -> Spot {
        do {
            let hit = try desktop.node(at: point)
            var path: [Node] = []
            var next = hit
            for _ in 0..<AimLimits.levelsToControl {
                guard let node = next else { break }
                let outline = try looks.outline(of: node)
                if outline.isPage || outline.role == "AXWindow" { break }
                if let kind = outline.kind {
                    let facts = try looks.facts(of: node, kind: kind)
                    return Spot(point: point, node: node, facts: facts, name: facts.name, isUnnamed: !facts.name.hasLetters)
                }
                path.append(node)
                next = try looks.parent(of: node)
            }
            let name = try looks.plainName(of: path)
            // A whole page or a drawing is no button.
            let isUnnamed = try name.isEmpty && path.first.map(looks.isButtonSized) ?? false
            return Spot(point: point, node: hit, facts: nil, name: name, isUnnamed: isUnnamed)
        } catch let error as AccessError where error != .notAllowed && !(error == .busy && canAskAgain) {
            return Spot(point: point, node: nil, facts: nil, name: "")
        }
    }

    private func visiblePart(of frame: CGRect, around node: Node, _ looks: Looks) throws -> CGRect? {
        var part: CGRect? = frame
        var next = try looks.parent(of: node)
        for _ in 0..<AimLimits.levels {
            guard let node = next, let now = part else { break }
            let outline = try looks.outline(of: node)
            if outline.cutsOffChildren || outline.isOnTop, let clip = outline.solidFrame {
                part = ScreenPart.of(now, in: clip)
            }
            // Nothing outside a window or a native menu or popover cuts it off.
            if ["AXWindow", "AXMenu", "AXPopover", "AXSheet", "AXDialog"].contains(outline.role) { break }
            next = try looks.parent(of: node)
        }
        return part
    }

    // MARK: - Aims

    private func at(_ spot: Spot, _ command: HandCommand, _ looks: Looks, isFocus: Bool = false) throws -> Aim {
        // The other end of a drag is a pixel, and that belongs to whatever is in front.
        try checkIsNoQuestion(spot, command)
        let owner = command.hasPixel ? nil : spot.owner
        var context = try context(for: command, kind: spot.facts?.kind, name: spot.name, around: spot.node, of: owner, looks)
        try checkIsInWindow(spot.point, of: context.app, command)
        context.isUnnamed = spot.isUnnamed
        if context.kind == .item, let node = spot.node { context.letter = try letter(of: node) }
        if context.kind == .link, let node = spot.node { context.address = try address(of: node) }
        if isFocus { (context.focus, context.draft) = (spot.node.map { FocusMark($0) }, spot.facts?.value) }
        return Aim(point: spot.point, label: Self.label(spot.name), context: try hosted(context, command, by: spot.node, looks))
    }

    /// While something else is in front, a pixel beside the window of the task belongs to whatever lies there, and the picture of Claude's is no proof of
    /// that any more.
    private func checkIsInWindow(_ point: CGPoint, of app: FrontApp?, _ command: HandCommand) throws {
        guard command.hasPixel, let app, app.sight != .inFront, let frame = app.frame, !frame.contains(point) else { return }
        throw HandsFailure.gone
    }

    /// Of a menu item's shortcut. Some apps do not say.
    func letter(of item: Node) throws -> String? {
        do { return try item.shortcutLetter() } catch let error as AccessError where ![.busy, .notAllowed].contains(error) { return nil }
    }

    private func address(of link: Node) throws -> String? {
        do { return try link.linkAddress() } catch let error as AccessError where ![.busy, .notAllowed].contains(error) { return nil }
    }

    private func atFocus(_ command: HandCommand, _ looks: Looks) throws -> Aim {
        let app = try desktop.frontApp()
        var node = try desktop.focusedNode()
        // Behind, the app may name what has the focus in another window, which the person uses or has used.
        let isElsewhere = try (app?.sight ?? .inFront) != .inFront && node.map { try !desktop.isInWorkplace($0) } ?? false
        if isElsewhere { node = nil }
        let kind = try node.flatMap { try looks.outline(of: $0).kind }
        if command.putsInLetters, kind == .password || desktop.isTypingProtected && kind?.isText != true {
            throw HandsFailure.passwordField
        }
        let facts = try node.flatMap { node in try kind.map { try looks.facts(of: node, kind: $0) } }
        let name = try facts?.name ?? (command.beginsWithPress ? node.map { try plainName(of: $0, looks) } : nil) ?? ""
        var context = try context(for: command, kind: kind, name: name, around: node, in: app, looks)
        context.isFocusElsewhere = isElsewhere
        context.isUnnamed = facts != nil && !name.hasLetters
        context.focus = node.map { FocusMark($0) }
        context.draft = kind?.isText == true ? facts?.value : nil
        context.extras.shortcut = try shortcut(of: command, in: app, kind: kind)
        return Aim(label: Self.label(name), context: try hosted(context, command, by: node, looks))
    }

    /// Of something with the focus that is no control: many pages draw a button as a plain box, and Return presses it.
    private func plainName(of node: Node, _ looks: Looks) throws -> String {
        guard asksBeforeRisky, try looks.isButtonSized(node) else { return "" }
        do {
            var path = [node]
            while path.count < AimLimits.levelsToControl, let last = path.last, let next = try looks.parent(of: last) {
                let outline = try looks.outline(of: next)
                if outline.kind != nil || outline.isPage || outline.role == "AXWindow" { break }
                path.append(next)
            }
            return try looks.plainName(of: path)
        } catch let error as AccessError where ![.busy, .notAllowed].contains(error) {
            return ""  // it can be used without
        }
    }

    private func atWindow(_ screens: [ScreenFrame]) throws -> Aim {
        guard let frame = try desktop.frontWindow()?.outline().solidFrame else {
            throw HandsFailure.system("the app shows no window to scroll")
        }
        guard let part = ScreenPart.of(frame, on: screens.map(\.frame)) else { throw HandsFailure.offScreen }
        return Aim(point: CGPoint(x: part.midX, y: part.midY), context: ActionContext(app: try desktop.frontApp()))
    }

    static func label(_ name: String) -> String {
        name.count > ListLimits.nameCharacters ? name.prefix(ListLimits.nameCharacters - 1) + "…" : name
    }

    private static func failure(_ error: AccessError) -> HandsFailure {
        switch error {
        case .gone: return .gone
        case .busy: return .notAnswering
        case .notAllowed: return .system("Wisp has no Accessibility permission")
        case .unsupported: return .system("the app does not support this")
        case .other(let code): return .system("accessibility error \(code)")
        }
    }
}

enum AimLimits {
    static let tries = 4
    static let betweenTries: Duration = .milliseconds(40)
    static let nodes = 400
    /// Some menus hold hundreds of items, such as a browser's history.
    static let menuNodes = 1_500
    /// How far up a dialog, a window or a scroll area is looked for. Web pages are deep.
    static let levels = 64
    static let levelsToControl = 8
    static let dialogNodes = 60
    /// The warning is often at the end. None of it is shown or sent.
    static let dialogCharacters = 4_000
    /// How long the parents of a target are taken to be the same. Covers the second aim, after the flight.
    static let parentsAge: Duration = .seconds(1)
}

private extension ElementKind {
    /// Not those that are called by what they hold or by a placeholder, which goes away with the first letter.
    var keepsItsName: Bool {
        switch self {
        case .field, .search, .area, .combo, .password, .popup, .slider, .stepper: return false
        default: return true
        }
    }
}

private extension HandCommand {
    /// Whether it puts characters into what has the focus.
    var putsInLetters: Bool {
        switch self {
        case .type: return true
        case let .key(chord, _): return chord.isTyping
        default: return false
        }
    }
}

private extension KeyChord {
    /// Whether it puts a character into a field.
    var isTyping: Bool {
        guard modifiers.isDisjoint(with: [.command, .control]) else { return false }
        if case .character = key { return true }
        return key == .named(.space)
    }
}
