import CoreGraphics

extension ElementReader {
    /// Reads the target afresh. An element that now has another name or kind counts as gone: apps use the same element for
    /// the next row of a list or the next step of a form. What cannot be found out about a pixel is left empty, because apps
    /// without an accessibility tree can only be used that way. An app that is busy, as it often is after a click, is asked
    /// again a few times.
    public func aim(_ command: HandCommand, on screens: [ScreenFrame]) async throws -> Aim {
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
        case is NodeLooks<Node>.Spent: return HandsFailure.system("too much there to be sure what it is")
        default: return error
        }
    }

    private func aimed(_ command: HandCommand, on screens: [ScreenFrame], canAskAgain: Bool) throws -> Aim {
        let spot = { (target: HandTarget, mayBeDimmed: Bool) in
            try self.spot(target, screens, mayBeDimmed: mayBeDimmed, canAskAgain: canAskAgain)
        }
        switch command {
        case .click(let target, _):
            return try at(spot(target, false), setsOff: true)
        case .type(let text, let target?):
            let spot = try spot(target, false)
            guard spot.facts?.kind != .password else { throw HandsFailure.passwordField }
            return try at(spot, setsOff: text.contains(where: \.isNewline))
        case .type(let text, nil):
            return try atFocus(isTyping: true, setsOff: text.contains(where: \.isNewline))
        case .key(let chord, _):
            return try atFocus(isTyping: chord.isTyping, setsOff: true)
        case .drag(let from, let to):
            let start = try at(spot(from, true), setsOff: false)
            let end = try spot(to, true).point
            return Aim(point: start.point, end: end, label: start.label, context: start.context)
        case .scroll(_, _, let target?):
            return try at(spot(target, true), setsOff: false)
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
    }

    private func spot(
        _ target: HandTarget, _ screens: [ScreenFrame], mayBeDimmed: Bool, canAskAgain: Bool
    ) throws -> Spot {
        switch target {
        case .pixel(let pixel):
            guard let point = screens.lazy.compactMap({ $0.point(of: pixel) }).first else { throw HandsFailure.offScreen }
            return try spot(at: point, canAskAgain: canAskAgain)
        case .element(let id):
            guard let listed = memory.listed[id] else { throw HandsFailure.gone }
            let looks = looksForAim()
            let outline = try looks.outline(of: listed.node)
            guard outline.kind == listed.kind else { throw HandsFailure.gone }
            let facts = try looks.facts(of: listed.node, kind: listed.kind)
            guard !listed.kind.keepsItsName || facts.name == listed.name else { throw HandsFailure.gone }
            guard mayBeDimmed || !facts.states.contains(.dimmed) else { throw HandsFailure.dimmed }
            guard let frame = outline.solidFrame, let part = try visiblePart(of: frame, around: listed.node, looks),
                  let seen = ScreenPart.of(part, on: screens.map(\.frame)) else { throw HandsFailure.offScreen }
            return Spot(point: CGPoint(x: seen.midX, y: seen.midY), node: listed.node, facts: facts)
        }
    }

    /// The control at the place or the nearest one around it.
    private func spot(at point: CGPoint, canAskAgain: Bool) throws -> Spot {
        do {
            let looks = looksForAim()
            let hit = try desktop.node(at: point)
            var next = hit
            for _ in 0..<AimLimits.levelsToControl {
                guard let node = next else { break }
                let outline = try looks.outline(of: node)
                if outline.isPage || outline.role == "AXWindow" { break }
                if let kind = outline.kind {
                    return Spot(point: point, node: node, facts: try looks.facts(of: node, kind: kind))
                }
                next = try node.parent()
            }
            return Spot(point: point, node: hit, facts: nil)
        } catch let error as AccessError where error != .notAllowed && !(error == .busy && canAskAgain) {
            return Spot(point: point, node: nil, facts: nil)
        }
    }

    private func visiblePart(of frame: CGRect, around node: Node, _ looks: NodeLooks<Node>) throws -> CGRect? {
        var part: CGRect? = frame
        var next = try node.parent()
        for _ in 0..<AimLimits.levels {
            guard let node = next, let now = part else { break }
            let outline = try looks.outline(of: node)
            if outline.cutsOffChildren || outline.isOnTop, let clip = outline.solidFrame {
                part = ScreenPart.of(now, in: clip)
            }
            // Nothing outside a window or a native menu or popover cuts it off.
            if ["AXWindow", "AXMenu", "AXPopover", "AXSheet", "AXDialog"].contains(outline.role) { break }
            next = try node.parent()
        }
        return part
    }

    // MARK: - Aims

    private func at(_ spot: Spot, setsOff: Bool) throws -> Aim {
        let name = spot.facts?.name ?? ""
        return Aim(
            point: spot.point, label: Self.label(name),
            context: try context(spot.facts, around: spot.node, setsOff: setsOff)
        )
    }

    private func atFocus(isTyping: Bool, setsOff: Bool) throws -> Aim {
        let looks = looksForAim()
        let node = try desktop.focusedNode()
        let kind = try node.flatMap { try looks.outline(of: $0).kind }
        if isTyping, kind == .password || desktop.isTypingProtected && kind?.isText != true {
            throw HandsFailure.passwordField
        }
        let facts = try node.flatMap { node in try kind.map { try looks.facts(of: node, kind: $0) } }
        let around = try setsOff && node == nil ? desktop.frontWindow() : node
        return Aim(label: Self.label(facts?.name ?? ""), context: try context(facts, around: around, setsOff: setsOff))
    }

    private func atWindow(_ screens: [ScreenFrame]) throws -> Aim {
        guard let frame = try desktop.frontWindow()?.outline().solidFrame else {
            throw HandsFailure.system("the app in front shows no window to scroll")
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
    static let dialogCharacters = 300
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

private extension KeyChord {
    /// Whether it puts a character into a field.
    var isTyping: Bool {
        guard modifiers.isDisjoint(with: [.command, .control]) else { return false }
        if case .character = key { return true }
        return key == .named(.space)
    }
}
