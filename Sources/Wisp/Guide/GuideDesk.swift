import Combine
import OSLog
import WispCore
import WispHandsCore

/// Guides the person: one step, one ring, and then silence until they have done it. One guide at a time, as `Tutor` has one ladder.
///
/// What Claude writes comes in here, `GuideCourse` knows the steps, `GuideWatch` notices that one is done, and `GuideRing` keeps the ring on its thing. This says
/// what comes next: GuideDesk+Steps.swift, and with Claude GuideDesk+Looks.swift.
@MainActor
final class GuideDesk: ObservableObject {
    enum Limits {
        /// Then it lies down by itself. "Continue" takes it up again for a while.
        static let patience: Duration = .seconds(600), memory: Duration = .seconds(3600)
        /// So many looks in a row that brought nothing forward, and Wisp waits for a word.
        static let looks = 2
        /// So often in a row an answer is thrown away because something has come up meanwhile. Some apps open one window after the other.
        static let latePictures = 2
    }

    /// What comes as soon as Wisp has nothing else to do.
    enum Due: Equatable {
        /// The step at hand is done.
        case next(isAsked: Bool)
        case look(GuideNote.Why, isAsked: Bool)
        /// The step at hand once more.
        case again(isBack: Bool)
    }

    static let log = Logger(subsystem: "com.valen.wisp", category: "guide")

    // What can be set from here on is set only in this class and its extensions.
    /// Nil as long as nobody is guided.
    @Published var course: GuideCourse?
    weak var state: AppState?
    var watch: GuideWatch?, ring: GuideRing?
    /// Who asks Claude for the looks of this guide, and what was said there.
    var helper = UUID(), talk: [Exchange] = []
    var due: Due?
    /// The steps as they were when Claude was asked last, until all of that answer is here.
    var asked: GuideCourse?
    /// What was there when the picture was taken that Claude is answering from, and when that was.
    var pictured: (list: ElementList, at: ContinuousClock.Instant)?
    var latePictures = 0
    /// Looks for the next step.
    var work: Task<Void, Never>?
    /// The looks since something went forward.
    var fruitless = 0
    /// Claude looks whether what they have drawn or dragged is right.
    var isChecking = false
    /// What they did for the step before, and what the window was like when that began.
    var signs: [StepProof.Sign] = [], before: ElementList?
    /// Where each step was, by its number.
    var places: [Int: Drawings.GuideMark] = [:]
    /// Wisp does the step at hand for them, and the guide goes on after that.
    var isHandedOver = false
    /// Claude has begun to answer what it was asked for the guide.
    var isTelling = false
    /// They have clicked on the ring while the rest of its step was still being written.
    var isPressed = false
    /// The last list that was read while a step was shown.
    var seen: ElementList?
    /// Since when it lies down.
    @Published var liesSince: ContinuousClock.Instant?
    var now: () -> ContinuousClock.Instant = { .now }
    private var splitter = GuideSplitter()
    /// The last answer that was about a step, as long as Wisp works on that. Everything else that it answers is something in between.
    private var ours: Task<Void, Never>?
    /// An answer to the person shows a step, and not all of it is here yet.
    private var isArriving = false
    /// The step that is watched for, as `GuideCourse.turn` counts them.
    private var watchedTurn: Int?
    private var lyingDown: Task<Void, Never>?, idle: AnyCancellable?

    var isOn: Bool { course != nil && liesSince == nil }
    /// The one that a question may be about.
    var current: GuideCourse? { liesSince.map { $0.duration(to: now()) < Limits.memory } ?? true ? course : nil }

    /// Whether it would take these words, or could with more of them. Only while a guide goes on. When in doubt yes.
    func mayMean(_ soFar: String) -> Bool { current != nil && GuideWords.mayBecomeWish(soFar) }
    func takes(_ wish: GuideWish) -> Bool { isOn || current != nil && wish == .goOn }

    /// - Parameter clicks: Where clicks in other apps come from.
    func connect(to state: AppState, hearing clicks: ClickHearing) {
        self.state = state
        let watch = GuideWatch(state.guideSenses(hearing: clicks))
        let ring = GuideRing(state.drawings) { [weak state] thing, display in
            guard let state else { return nil }
            // Looking for words takes a picture, also if nobody is sent that.
            return await state.markFinder.place(of: state.isLookingAlong ? thing : .init(control: thing.control), on: display)
        }
        watch.onNews = { [weak self] in self?.heard($0) }
        watch.onDrag = { [weak self, weak ring] in
            if let mark = ring?.dragged(from: $0, to: $1) { self?.wasDragged(to: mark) }
        }
        watch.onHurry = { [weak self] in self?.wentOn() }
        watch.onList = { [weak self, weak ring] in
            self?.seen = $0
            ring?.seen(in: $0)
        }
        ring.onDraw = { [weak self] in self?.ringMoved(to: $0) }
        state.drawings.onLook = { [weak self] in self?.looked(at: $0) }
        state.drawings.onScroll = { [weak ring, weak watch] in
            ring?.scrolled()
            watch?.scrolled()
        }
        (self.watch, self.ring) = (watch, ring)
        // A phase is announced before it is stored.
        idle = state.$phase.filter { $0 == .idle }.sink { [weak self] _ in Task { self?.isFree() } }
    }

    // MARK: - What Claude writes

    /// Claude begins to write. What was left of the reply before is of no use.
    func replyBegins() {
        isTelling = asked != nil
        splitter = GuideSplitter()
        if let course { self.course = course.hearing() }
    }

    /// Takes the next piece of a reply and returns it without the lines of a guide. Whatever is left is drawn, spoken and carried out.
    func words(in piece: String) -> String {
        let (next, pieces) = splitter.appending(piece)
        splitter = next
        return pieces.map(taken).joined()
    }

    /// The same for what was held back at the end of a reply.
    func lastWords() -> String {
        defer { splitter = GuideSplitter() }
        return splitter.finish().map(taken).joined()
    }

    private func taken(_ piece: GuidePiece) -> String {
        switch piece {
        case let .text(words): return words
        case let .line(line):
            // Whoever is at the door gets an answer, and no guide. And while Wisp works nobody is led: a question in between has a short answer.
            if let state, state.door.guest == nil, !state.isActing { take(line, state) }
            return ""
        }
    }

    private func take(_ line: GuideLine, _ state: AppState) {
        let next = GuideCourse.after(line, course)
        guard next != course else { return }
        if case .goal = line { begins() }
        // Claude has looked and found it done.
        if isChecking, next?.turn != course?.turn, let mark = ring?.mark ?? course?.step.flatMap({ places[$0.number] }) { state.drawings.tick = GuideTick(beside: mark) }
        (course, isChecking) = (next, isChecking && next?.turn == course?.turn)
        if state.isLookingAlong { watch?.hears() }
        state.drawings.answer.isStep = course?.isFinished == false
        isArriving = asked == nil
        isOurs()
    }

    /// A reply is over, and all that it has drawn has arrived.
    /// - Parameter isLook: Wisp has asked for the guide, and the person has asked nothing.
    func heardAll(_ words: String, isLook: Bool = false) {
        guard let state, let course, state.door.guest == nil else { return }
        let hasStep = state.drawings.answer.isStep && (isLook ? state.drawings.hasDrawn : true)
        if isLook { (due, asked) = (nil, nil) }
        isArriving = false
        self.course = course.saying(words).heardAll(hasMarked: hasStep)
        guard self.course?.isFinished != true else { return finish() }
        guard watchedTurn != self.course?.turn else { return }
        state.drawings.keeper.dropGuides()
        shown(at: state.drawings.comingGuideMark)
    }

    // MARK: - One step

    /// Another guide begins, and the one before is over.
    private func begins() {
        if course != nil {
            letGo()
            forget()
        }
        guard let state else { return }
        state.connector.warmGuest(helper, as: .guide, model: state.model, system: GuideNote.system)
    }

    /// The step at hand can be seen, or will be in a moment.
    /// - Parameters:
    ///   - mark: Its ring. Nil for a step without one.
    ///   - list: The controls as they are now, if they were read already.
    ///   - element: Its control, if that is known.
    func shown(at mark: Drawings.GuideMark?, in list: ElementList? = nil, on element: ScreenElement? = nil) {
        guard let state, let course, let step = course.step else { return }
        (watchedTurn, liesSince) = (course.turn, nil)
        if let mark { places[step.number] = mark }
        showSlip()
        staysAwake()
        work?.cancel()
        work = Task { [weak self, weak state] in
            // Without a list only the place counts.
            guard let read = await Self.controls(list, of: state), !Task.isCancelled, let self, self.course?.turn == course.turn else { return }
            let element = element ?? (isPressed ? nil : mark.flatMap { state?.control(under: $0, in: read) })
            if let element { self.course = self.course?.about(kind: element.kind.rawValue, name: element.name) }
            follow(mark, on: element)
            (before, seen) = (read, read)
            guard let state, state.isLookingAlong else { return }
            state.drawings.watchers.insert(.guide)  // also for a step without a ring
            // The control of the next step is proof as well: many menus open as soon as somebody points at them.
            let next = step.ends.contains(.click) ? course.ahead.prefix(1).map { GuideEnd.see($0.name) } : []
            let place = element?.frame ?? mark.map { QuartzSpace.flipped($0.place, mainHeight: TaskCamera.mainHeight) }
            watch?.begin(StepProof.Step(ends: step.ends + next, control: element.flatMap(NamedControl.init), place: place, before: read))
            if isPressed, step.ends.contains(.click) { stepIsDone(isAsked: false) }
            isPressed = false
        }
    }

    static func controls(_ list: ElementList?, of state: AppState?) async -> ElementList? {
        if let list { return list }
        do { return try await state?.hands.controlsInFront() } catch {
            log.error("The controls could not be read: \(error.localizedDescription, privacy: .public)")
            return ElementList(app: nil, elements: [])
        }
    }

    private func follow(_ mark: Drawings.GuideMark?, on element: ScreenElement?) { if let mark { ring?.begin(mark, on: element) } else { ring?.end() } }

    private func showSlip() {
        guard let state, let course else { return }
        state.drawings.workSlips.show(WorkSlip("\(course.goal), step \(course.step?.number ?? 1)", buttons: [
            .init(name: "Back") { [weak self] in self?.pressed(.back) }, .init(name: "Next") { [weak self] in self?.pressed(.next) },
            .init(name: "End the guide", sign: .cross) { [weak self] in self?.pressed(.stop) },
        ]), for: .guide)
    }

    /// Where all windows are, twice a second.
    private func looked(at windows: [DeskWindow]) {
        guard isOn else { return }
        ring?.looked(at: windows)
        if let own = watch?.step?.before.app?.windowNumber.map(UInt32.init), own == state?.drawings.keeper.guidesWindow, !windows.contains(where: { $0.number == own }) {
            watch?.windowClosed()
        }
        watch?.tick()
    }

    /// Their next try begins there.
    private func wasDragged(to mark: Drawings.GuideMark) {
        guard let step = course?.step, let list = seen ?? before else { return }
        places[step.number] = mark
        watch?.moves(to: QuartzSpace.flipped(mark.place, mainHeight: TaskCamera.mainHeight), in: list)
    }

    private func ringMoved(to place: CGRect) {
        guard let turn = course?.turn else { return }
        Task { [weak self] in
            guard let list = await Self.controls(nil, of: self?.state), let self, course?.turn == turn else { return }
            watch?.moves(to: QuartzSpace.flipped(place, mainHeight: TaskCamera.mainHeight), in: list)
        }
    }

    // MARK: - The end

    /// Something has happened, so it does not lie down yet.
    func staysAwake() {
        lyingDown?.cancel()
        lyingDown = Task { [weak self] in
            // Sleeping only fails when something has happened.
            do { try await Task.sleep(for: Limits.patience) } catch { return }
            if !Task.isCancelled { self?.lieDown() }
        }
    }

    /// Nobody does anything any more. Nothing of it can be seen from now on, and nothing is watched.
    func lieDown() {
        guard isOn else { return }
        letGo()
        liesSince = now()
    }

    /// All of its steps are done, and that was just said.
    private func finish() {
        letGo()
        forget()
    }

    /// They have had enough, or something else begins.
    /// - Parameter isStopped: What it is saying ends as well.
    func end(isStopped: Bool = false) {
        guard course != nil else { return }
        if isStopped, isShowing { state?.cancel() }
        letGo()
        forget()
    }

    private func letGo() {
        [work, lyingDown].forEach { $0?.cancel() }
        (work, lyingDown, due, asked, watchedTurn, pictured) = (nil, nil, nil, nil, nil, nil)
        (isHandedOver, isChecking, isArriving, isTelling, isPressed) = (false, false, false, false, false)
        watch?.end()
        ring?.end()
        state?.drawings.dropGuideMark()
        state?.drawings.workSlips.show(nil, for: .guide)
    }

    private func forget() {
        (course, talk, places, signs, before, seen, fruitless, liesSince) = (nil, [], [:], [], nil, nil, 0, nil)
        state?.connector.endGuest(helper)
        helper = UUID()
    }

    // MARK: - Whether Wisp is free

    /// It is telling a step now, or thinking about one.
    var isShowing: Bool { state.map { $0.isAnswering && ours != nil && $0.replyTask == ours } ?? false }
    func isOurs() { ours = state?.replyTask }
    /// They talk, or something of theirs is answered or done.
    var isBusy: Bool { state.map { $0.isHeld || $0.paused != nil || $0.isActing || $0.isAnswering && !isShowing } ?? true }

    private func isFree() {
        guard isOn, !isBusy, !isShowing else { return }
        if isHandedOver { return handedBack() }
        if let due {
            self.due = nil
            return does(due)
        }
        guard isArriving else { return ring?.restore() ?? () }
        isArriving = false  // it was cut off, so what is there has to do
        if course?.step == nil { end() } else { shown(at: state?.drawings.guideMark) }
    }
}
