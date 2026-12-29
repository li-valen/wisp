import CoreGraphics
import WispCore

/// Whether the person has done a step of a guide.
///
/// "Done" by mistake is worse than waiting a little longer, so whatever is not certain is `unknown`.
public enum StepProof: Equatable, Sendable {
    /// `notYet`: what the step is about is still there, and nothing says that it was done.
    case done, notYet
    /// They are somewhere else in the same app, and what the step is about is not there any more.
    case elsewhere
    case unknown

    /// What was heard since the step was shown. Never what somebody has typed.
    public enum Sign: Equatable, Sendable {
        /// In Quartz global points.
        case click(at: CGPoint, count: Int, isRight: Bool)
        case drag(from: CGPoint, to: CGPoint)
        /// They pressed Return in the field, as its app says, or went on to another one.
        case leftField
        /// Their window was scrolled, so what is not in the list may only be out of view.
        case scroll
        /// The window that was in front when the step was shown is closed, and not only behind another one.
        case closedWindow
        /// Nothing has happened for this long.
        case rest(Duration)
    }

    /// What a step is about, and what the window was like when it was shown.
    public struct Step: Equatable, Sendable {
        public let ends: [GuideEnd]
        /// Nil if the list had none there. Then only the place counts.
        public let control: NamedControl?
        /// What is marked, in Quartz global points.
        public let place: CGRect?
        /// Read again whenever the mark is drawn anew: a click is looked for where the control was in this one.
        public let before: ElementList

        public init(ends: [GuideEnd], control: NamedControl?, place: CGRect?, before: ElementList) {
            (self.ends, self.control, self.place, self.before) = (ends, control, place, before)
        }
    }

    /// Whoever types may only be looking for the next word.
    public static let restAfterTyping: Duration = .milliseconds(1500)

    /// - Parameters:
    ///   - signs: In their order.
    ///   - now: The list after them. Nil if nobody has looked yet. A click is enough without one.
    public static func of(_ step: Step, after signs: [Sign], now: ElementList?) -> StepProof {
        let look = GuideLook(step: step, signs: signs, now: now)
        if step.ends.contains(where: look.isDone) { return .done }
        guard now != nil else { return .unknown }
        if look.isThere { return .notYet }
        return look.isElsewhere ? .elsewhere : .unknown
    }

    /// Whether a picture could tell more: something was dragged or clicked at the place of a step that is done by hand.
    public static func needsPicture(_ step: Step, after signs: [Sign]) -> Bool {
        guard step.ends.contains(.hand) else { return false }
        return signs.contains { sign in
            switch sign {
            case let .drag(from, to): return isNear(from, step.place) || isNear(to, step.place)
            case let .click(at, _, _): return isNear(at, step.place)
            case .leftField, .scroll, .closedWindow, .rest: return false
            }
        }
    }

    /// A handle sticks out of what it belongs to.
    private static let reachOfAHand: CGFloat = 24

    private static func isNear(_ point: CGPoint, _ place: CGRect?) -> Bool {
        place.map { $0.insetBy(dx: -reachOfAHand, dy: -reachOfAHand).contains(point) } ?? true
    }
}

/// One look at a step.
private struct GuideLook {
    /// Around a control. People hit a small one only nearly, and many apps take that.
    private static let margin: CGFloat = 4

    let step: StepProof.Step
    let signs: [StepProof.Sign]
    let now: ElementList?

    func isDone(_ end: GuideEnd) -> Bool {
        switch end {
        case .click: return hasClicked { count, isRight in count > 0 && !isRight } || hasPulled
        case .double: return hasClicked { count, isRight in count > 1 && !isRight }
        case .right: return hasClicked { _, isRight in isRight }
        case .type: return isFilled
        case let .see(name): return hasCome(GuideName(name))
        case let .gone(name): return hasGone(GuideName(name))
        case .hand, .said: return false
        }
    }

    // MARK: - Clicks

    /// The control in the list from before. Nil without one, or if two have its name.
    private var control: ScreenElement? { step.control?.find(in: step.before) }

    private func hasClicked(_ fits: (Int, Bool) -> Bool) -> Bool {
        signs.contains { if case let .click(at, count, isRight) = $0 { fits(count, isRight) && isHit(at) } else { false } }
    }

    /// Pressed on the menu, pulled down and let go on the item.
    private var hasPulled: Bool {
        guard control?.kind == .item else { return false }
        return signs.contains { if case let .drag(_, to) = $0 { isHit(to) } else { false } }
    }

    private func isHit(_ point: CGPoint) -> Bool {
        guard let place = control?.frame ?? step.place, place.insetBy(dx: -Self.margin, dy: -Self.margin).contains(point) else { return false }
        guard let control else { return true }
        let isCovered = !control.isOnTop && step.before.elements.contains { $0.isOnTop && $0.frame.contains(point) }
        // A dimmed one does nothing, unless it could be pressed by then. That it is gone says so.
        return !isCovered && (!control.states.contains(.dimmed) || (now != nil && isGone))
    }

    // MARK: - Typing

    /// The field in a list: by its name, and one without a name by its place, as every field for a password is.
    private func field(in list: ElementList) -> ScreenElement? {
        if let control = step.control, let found = control.find(in: list) { return found }
        guard let place = step.place else { return nil }
        return list.elements.first { ($0.kind.isText || $0.kind == .password) && $0.frame.contains(CGPoint(x: place.midX, y: place.midY)) }
    }

    private var isFilled: Bool {
        guard let now, let field = field(in: now) else { return false }
        if field.kind == .password { return signs.contains(.leftField) }
        let hasRested = signs.contains { if case let .rest(time) = $0 { time >= StepProof.restAfterTyping } else { false } }
        guard signs.contains(.leftField) || hasRested, let value = field.value, value.contains(where: { !$0.isWhitespace }) else { return false }
        return value != self.field(in: step.before)?.value
    }

    // MARK: - What has come and gone

    private var isSameApp: Bool {
        guard let app = now?.app, let before = step.before.app else { return true }
        return app.isSame(as: before)
    }

    /// Something that was there all the time proves nothing.
    private func hasCome(_ name: GuideName) -> Bool {
        guard let now else { return false }
        if let app = now.app, name.isTitle(of: app), !(step.before.app.map(name.isTitle) ?? false) { return true }
        guard isSameApp, !step.before.elements.contains(where: name.isName) else { return false }
        return now.elements.contains { name.isName(of: $0) && ($0.isOnTop || !step.before.isCut) }
    }

    private func hasGone(_ name: GuideName) -> Bool {
        guard let now, isSameApp else { return false }
        if let before = step.before.app, let app = now.app, name.isTitle(of: before), !name.isTitle(of: app) {
            // Another window is in front. The one that was there may only be behind it.
            let isOneWindow = before.windowNumber == nil || app.windowNumber == nil || before.windowNumber == app.windowNumber
            return isOneWindow || signs.contains(.closedWindow)
        }
        return step.before.elements.contains(where: name.isName) && !now.elements.contains(where: name.isName) && isWhole(now)
    }

    /// Whether what is missing in this list is really not there.
    private func isWhole(_ list: ElementList) -> Bool { !list.isCut && !list.elements.isEmpty && !signs.contains(.scroll) }

    // MARK: - Where they are

    var isThere: Bool {
        guard let now else { return false }
        if step.ends.contains(.type), field(in: now) != nil { return true }
        guard let control = control.flatMap(NamedControl.init) else { return false }
        return now.elements.contains(where: control.fits)
    }

    private var isGone: Bool { control != nil && !isThere }

    var isElsewhere: Bool {
        guard let now, isGone, isSameApp, isWhole(now) else { return false }
        return signs.contains {
            switch $0 {
            case .click, .drag, .leftField, .closedWindow: true
            case .scroll, .rest: false
            }
        }
    }
}

/// A name in an `@until`: of a control, a window or an app.
private struct GuideName {
    private let control: NamedControl
    private let words: [String]

    init(_ name: String) { (control, words) = (NamedControl(nil, name), Self.words(name)) }

    /// A pop-up button is often known by what is chosen in it. What somebody has typed is never looked at.
    func isName(of element: ScreenElement) -> Bool {
        if control.fits(element) { return true }
        guard element.kind == .popup, let value = element.value else { return false }
        return !words.isEmpty && Self.words(value) == words
    }

    /// "Export" is a window called "Export Your Document", too.
    func isTitle(of app: FrontApp) -> Bool {
        if Self.words(app.name) == words { return true }
        let title = Self.words(app.window)
        return !words.isEmpty && title.indices.contains { title[$0...].starts(with: words) }
    }

    private static func words(_ text: String) -> [String] { text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init) }
}
