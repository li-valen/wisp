import AppKit
import OSLog
import WispCore
import WispHandsCore

/// What a guide hears and sees of this Mac. A stand-in in tests.
@MainActor
struct GuideSenses {
    typealias Instant = ContinuousClock.Instant

    /// Clicks in other apps, until `unfollow` gets what this returns.
    let follow: (@escaping (OutsideClick) -> Void) -> Any?
    var unfollow: (Any) -> Void = { NSEvent.removeMonitor($0) }
    var isButtonDown: () -> Bool = { NSEvent.pressedMouseButtons != 0 }
    /// Whether a window of another app than this one is on top there, see `ClickHearing`.
    var isOfAnother: (CGPoint, Int32) -> Bool = { _, _ in false }
    /// Listens to what the app in front says about itself, or stops that.
    let listen: (Bool) async -> Void
    /// When it last said that something has changed. Now if it says nothing at all.
    let lastChange: () async -> Instant?
    let controls: () async throws -> ElementList
    /// How long their hands have rested.
    let person: () -> Person
    /// Whether that place, in AppKit coordinates, is on the menu bar.
    var isMenuBar: (CGPoint) -> Bool = { _ in false }
    var mainHeight: @MainActor () -> CGFloat = { TaskCamera.mainHeight }
    var now: () -> Instant = { .now }
}

/// Notices when a step of a guide is done, without a word and without asking anybody. `StepProof` decides, and this brings it what it has to know:
///
/// 1. the click of the person, and where that was,
/// 2. that the app says something has changed, and never what,
/// 3. the list of controls, once after one of these.
///
/// No key is read, no picture is taken, and while nothing happens nothing is done.
@MainActor
final class GuideWatch {
    enum News: Equatable {
        case done
        /// They have dragged or drawn something. Only a picture can tell whether that was it.
        case triedByHand
        /// What the step is about is gone, and their hands rest.
        case astray
    }

    enum Pace {
        /// A click so soon after a ring has come was meant for what was there before.
        static let tooSoon: Duration = .milliseconds(100)
        /// How far a hand may slip between pressing and letting go. In points.
        static let slip: CGFloat = 6
        static let glance: Duration = .milliseconds(30)
        /// How long nothing has to change before the controls are read, and how long that is waited for.
        static let quiet: Duration = .milliseconds(60), unmoved: Duration = .milliseconds(180), patience: Duration = .milliseconds(600)
        /// After something was drawn by hand, and before their hands count as resting.
        static let afterHand: Duration = .milliseconds(400), rest = StepProof.restAfterTyping
        /// Between two looks at an app in which something changes all the time by itself.
        static let ownChanges: Duration = .seconds(2)
    }

    private static let log = Logger(subsystem: "com.valen.wisp", category: "guide")

    var onNews: (News) -> Void = { _ in }
    /// Called with every list that was read, before anything is made of it.
    var onList: (ElementList) -> Void = { _ in }
    /// They have dragged something, in AppKit coordinates.
    var onDrag: (_ from: CGPoint, _ to: CGPoint) -> Void = { _, _ in }
    /// They have clicked something although no step was shown.
    var onHurry: () -> Void = {}
    private let senses: GuideSenses
    private(set) var step: StepProof.Step?
    /// What was heard since the step was shown.
    private(set) var signs: [StepProof.Sign] = []
    /// What they have clicked since the last step was done, before another one was shown.
    private(set) var hurried: [StepProof.Sign] = []
    private var shownAt: GuideSenses.Instant, lookedAt: GuideSenses.Instant?
    /// The button is down.
    private var press: OutsideClick?
    /// Whether the cursor was in the field of this step.
    private var wasInField = false
    private var hasTriedByHand = false
    private var monitor: Any?
    private var looking: Task<Void, Never>?, waiting: Task<Void, Never>?, holding: Task<Void, Never>?, listening: Task<Void, Never>?

    init(_ senses: GuideSenses) { (self.senses, shownAt) = (senses, senses.now()) }

    // MARK: - One step after the other

    func begin(_ step: StepProof.Step) {
        rest()
        (self.step, signs, hurried, shownAt, lookedAt) = (step, [], [], senses.now(), senses.now())
        (wasInField, hasTriedByHand) = (field(in: step.before)?.states.contains(.focused) == true, false)
        hears()
    }

    /// Hears clicks from now on, also while no step is shown yet.
    func hears() {
        guard monitor == nil else { return }
        monitor = senses.follow { [weak self] in self?.heard($0) }
        if monitor == nil { Self.log.error("Clicks cannot be heard") }  // "next" still works
        listen(true)
    }

    /// The ring was drawn anew, so a click counts there now. What they have typed so far still counts from the start.
    func moves(to place: CGRect, in list: ElementList) {
        guard let old = step else { return }
        step = StepProof.Step(ends: old.ends, control: old.control, place: place, before: old.ends.contains(.type) ? old.before : list)
        signs = signs.filter { if case .click = $0 { false } else { true } }
    }

    /// Nothing is looked for between two steps, and the next one begins at once.
    func rest() {
        [looking, waiting, holding].forEach { $0?.cancel() }
        (looking, waiting, holding, step, press) = (nil, nil, nil, nil, nil)
    }

    func end() {
        rest()
        guard let monitor else { return }
        senses.unfollow(monitor)
        self.monitor = nil
        listen(false)
    }

    private func listen(_ isOn: Bool) {
        listening = Task { [listening, senses] in
            await listening?.value
            await senses.listen(isOn)
        }
    }

    // MARK: - Clicks

    private func heard(_ click: OutsideClick) {
        guard let step else { return hurries(click) }
        guard shownAt.duration(to: senses.now()) >= Pace.tooSoon else { return press = nil }
        guard click.isDown else {
            if let press, press.isRight == click.isRight { landed(press, letGoAt: click.place) }
            return
        }
        // The ring is out of sight then, and whatever they click is none of the guide's business.
        if let own = step.before.app?.pid, senses.isOfAnother(click.place, own) { return press = nil }
        // A menu opens when the button goes down, and nobody may ever hear of the rest.
        if click.isRight || [.item, .popup].contains(step.control?.kind) || senses.isMenuBar(click.place) { return landed(click, letGoAt: click.place) }
        press = click
        holding?.cancel()
        holding = Task { [weak self, senses] in
            repeat {
                do { try await Task.sleep(for: Pace.glance) } catch { return }
            } while senses.isButtonDown()
            if !Task.isCancelled, let self, press == click { landed(click, letGoAt: click.place) }
        }
    }

    /// The second half of a double click is no step.
    private func hurries(_ click: OutsideClick) {
        guard click.isDown, click.count == 1 else { return }
        hurried += [.click(at: onQuartz(click.place), count: 1, isRight: click.isRight)]
        onHurry()
    }

    /// Whether they have clicked there already, before the ring could come.
    func hasHurried(to place: CGRect) -> Bool { hurried.contains { if case let .click(at, _, _) = $0 { place.contains(at) } else { false } } }

    private func landed(_ click: OutsideClick, letGoAt end: CGPoint) {
        holding?.cancel()
        press = nil
        guard let step else { return }
        let (from, to) = (onQuartz(click.place), onQuartz(end)), way = hypot(from.x - to.x, from.y - to.y)
        signs += [way > Pace.slip ? .drag(from: from, to: to) : .click(at: from, count: click.count, isRight: click.isRight)]
        if StepProof.of(step, after: signs, now: nil) == .done { return tell(.done) }
        if way > Pace.slip { onDrag(click.place, end) }
        look(afterSettling: true)
    }

    private func onQuartz(_ place: CGPoint) -> CGPoint { QuartzSpace.flipped(place, mainHeight: senses.mainHeight()) }

    // MARK: - Windows

    /// Something was scrolled. What is not in the list may only be out of view.
    func scrolled() {
        guard step != nil else { return }
        if signs.last != .scroll { signs += [.scroll] }
        look(afterSettling: true)
    }

    /// The window that was in front with this step is gone, and not only behind another one or minimized.
    func windowClosed() {
        guard step != nil, !signs.contains(.closedWindow) else { return }
        signs += [.closedWindow]
        look(afterSettling: true)
    }

    // MARK: - Looks

    /// Call it twice a second. It costs nothing unless something has changed.
    func tick() {
        guard step != nil, looking == nil else { return }
        looking = Task { [weak self] in
            guard let self, let change = await senses.lastChange(), !Task.isCancelled else { self?.looking = nil; return }
            guard isWorthALook(after: change) else { return looking = nil }
            if hasActed(since: lookedAt) { signs = signs.filter { $0 != .rest(Pace.rest) } }
            await look()
        }
    }

    /// In a menu, pointing at something is enough to open the next one.
    private func hasActed(since moment: GuideSenses.Instant?) -> Bool {
        guard let moment else { return true }
        let person = senses.person()
        return (step?.control?.kind == .item ? person.quiet() : person.sinceUse()) < moment.duration(to: senses.now())
    }

    private func isWorthALook(after change: GuideSenses.Instant) -> Bool {
        guard let lookedAt else { return true }
        return change > lookedAt && (hasActed(since: lookedAt) || lookedAt.duration(to: senses.now()) >= Pace.ownChanges)
    }

    private func look(afterSettling settles: Bool = false) {
        looking?.cancel()
        looking = Task { [weak self] in
            guard let self else { return }
            if settles { do { try await settle() } catch { return } }
            await look()
        }
    }

    private func look() async {
        let begun = senses.now()
        do {
            let list = try await senses.controls()
            guard !Task.isCancelled else { return }
            (lookedAt, looking) = (begun, nil)
            onList(list)
            judge(list)
        } catch {
            guard !Task.isCancelled else { return }
            (lookedAt, looking) = (begun, nil)
            Self.log.error("The controls could not be read: \(error.localizedDescription, privacy: .public)")
        }
    }

    func lastChange() async -> GuideSenses.Instant? { await senses.lastChange() }

    /// Until the screen has come to rest after something that was done.
    func settle() async throws {
        let start = senses.now()
        while start.duration(to: senses.now()) < Pace.patience {
            try await Task.sleep(for: Pace.glance)
            try Task.checkCancellation()
            let (last, now) = (await senses.lastChange(), senses.now())
            if let last, last > start { if last.duration(to: now) >= Pace.quiet { return } } else if start.duration(to: now) >= Pace.unmoved { return }
        }
    }

    // MARK: - What it means

    private func field(in list: ElementList) -> ScreenElement? { step.flatMap { step in step.ends.contains(.type) ? step.control?.find(in: list) : nil } }

    private func judge(_ list: ElementList) {
        guard let step else { return }
        let proof = StepProof.of(step, after: signs, now: list)
        // They have something else in front, and will be back.
        if proof != .done, let app = list.app?.pid, let own = step.before.app?.pid, app != own { return waiting?.cancel() ?? () }
        if let isInField = field(in: list)?.states.contains(.focused) {
            if wasInField, !isInField { signs += [.leftField] }
            wasInField = isInField
        }
        waiting?.cancel()
        switch signs.last == .leftField ? StepProof.of(step, after: signs, now: list) : proof {
        case .done: tell(.done)
        case .elsewhere: onceTheyRest { [weak self] in self?.tell(.astray) }
        case .notYet, .unknown:
            if StepProof.needsPicture(step, after: signs) {
                let pause = hasTriedByHand ? Pace.rest : Pace.afterHand
                hasTriedByHand = true
                onceTheyRest(for: pause) { [weak self] in self?.tell(.triedByHand) }
            } else if step.ends.contains(.type), signs.last != .rest(Pace.rest) {
                onceTheyRest { [weak self] in
                    self?.signs += [.rest(Pace.rest)]
                    self?.look()
                }
            }
        }
    }

    /// Something that they do meanwhile brings another look, and with it another decision.
    private func onceTheyRest(for time: Duration = Pace.rest, _ act: @escaping () -> Void) {
        let since = shownAt
        waiting = Task { [weak self, senses] in
            while true {
                let quiet = senses.person().sinceUse()
                // Whatever has changed, it was not them. Nobody is asked about that.
                guard quiet < since.duration(to: senses.now()) else { return }
                if quiet >= time { break }
                do { try await Task.sleep(for: max(Pace.glance, time - quiet)) } catch { return }
            }
            if !Task.isCancelled, self?.step != nil { act() }
        }
    }

    private func tell(_ news: News) {
        if news == .done { rest() }
        // It is asked about once, and then only the next try counts.
        if news == .triedByHand { signs = signs.filter { if case .drag = $0 { false } else { true } } }
        onNews(news)
    }
}
