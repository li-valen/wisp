import AppKit
import Combine
import WispCanvas
import WispCore

/// Draws the companion on top of every screen, next to the pointer or beside an element it was sent to.
///
/// Frames are only produced while something moves: mouse events start the display link and it stops once the companion
/// has settled, so a still pointer costs nothing.
@MainActor
final class Overlay {
    private let model = CompanionModel()
    private var motion: CompanionMotion
    private var sway = EmberSway()
    private var stages: [any CompanionStage] = []
    private let screens: () -> [CGRect]
    private let makeStage: MakeStage
    /// Whether the ember is to be seen. Hidden, only what is written comes, for as long as it stands there.
    private var isShown = false
    private var isUp: Bool { !stages.isEmpty }
    private var mouseMonitors: [Any] = []
    private var subscriptions: Set<AnyCancellable> = []
    private var noteTimeout: Task<Void, Never>?
    private var homeward: Task<Void, Never>?
    /// Hidden, the windows go once the last slip has faded.
    private var leaving: Task<Void, Never>?
    private static let fade: Duration = .milliseconds(200)
    /// What Wisp has said by itself last. It is there for as long as it takes to read, also when the voice is done, or until it is taken back.
    private var note: CompanionNote?
    private var hasNotice: Bool { note != nil }
    /// While Wisp acts, the companion flies from step to step, and what it has to say comes along. The names of the buttons wait until that was
    /// read: nobody misses one, and "press Esc twice" would be gone at once.
    private var isActing = false
    private var isReading: Bool { (isActing || note?.takesTime == true) && hasNotice && (noteTimeout != nil || note?.stays == true) }
    /// While Wisp works, or somebody else has it work.
    private let aside: CompanionAside
    /// In points. A flight this short is not worth waiting for.
    private static let nearby = 6.0
    /// The way there, and long enough to see where it is.
    private static let visitLength: Duration = .seconds(4)
    /// What is written now, also while it cannot be seen.
    private var slip: WrittenVoice.Slip?
    /// What the person circled, which the companion must not hide.
    private var circled: [CGRect] = []
    /// What else is there while it writes.
    private var ground = WrittenGround()
    private lazy var ticker = FrameTicker { [weak self] elapsed in self?.advance(by: elapsed) ?? false }

    typealias MakeStage = (CGRect, CompanionModel) -> any CompanionStage

    /// A test has made-up screens and stages, because none may open these windows.
    init(state: AppState, screens: @escaping () -> [CGRect] = { NSScreen.screens.map(\.frame) }, makeStage: MakeStage? = nil) {
        (self.screens, self.makeStage) = (screens, makeStage ?? { OverlayStage(frame: $0, model: $1) })
        motion = .resting(at: NSEvent.mouseLocation)
        aside = CompanionAside { [weak state] in state?.isWritingAtPointer ?? false }
        model.isMotionReduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        aside.onLook = { [weak self] in self?.wake() }
        aside.isRead = { [model] in model.isRead }
        aside.papers = { [weak state] in state.map { $0.drawings.boards.map(\.frame) + [$0.drawings.panelFrame()].compactMap { $0 } } ?? [] }
        state.drawings.waitingPlace = { [weak aside] in aside?.room }
        observe(state)
        observeSystem()
    }

    // MARK: - Commands

    func show() {
        guard !isShown else { return }
        isShown = true
        model.isAway = false
        putUp()
        if case .failed(let message) = model.phase { show(CompanionNote(words: message)) }
    }

    func hide() {
        guard isShown else { return }
        isShown = false
        model.isAway = true
        homeward?.cancel()
        clearBubble()
        motion = .resting(at: home() ?? motion.position)
        write(slip)
        render()  // a sentence that is being read stays, beside the pointer
    }

    /// Sends the companion to a point on the desktop, in AppKit global coordinates, where it shows `label`.
    /// A point that is on no screen is moved to the edge of the closest one.
    /// - Parameters:
    ///   - tint: What can be seen on the screen there.
    ///   - isRinged: Whether the very place gets a small ring.
    ///   - limit: The longest the flight may take, in seconds, when something waits for it.
    /// - Returns: How long it takes. 0 when nothing can be seen flying: the companion is hidden, is there already, or only fades.
    @discardableResult
    func fly(to target: CGPoint, label: String, tint: MarkTint = .coral, isRinged: Bool = true, within limit: Double = .infinity) -> Double {
        homeward?.cancel()
        guard isShown, target.x.isFinite, target.y.isFinite, let screen = screenFrame(near: target) else { return 0 }
        if !isReading { clearBubble() }
        var perch = Perch(target: screen.nearestPoint(to: target), label: label, screen: screen)
        (perch.spot, perch.tint) = (isRinged ? screen.nearestPoint(to: target) : nil, tint)
        let way = hypot(perch.center.x - motion.position.x, perch.center.y - motion.position.y)
        let flight = FlightPath(from: motion.position, to: perch.center, within: limit)
        motion = motion.departing(for: perch, within: limit)
        wake()
        return model.isMotionReduced || way <= Self.nearby ? 0 : flight.duration
    }

    /// Flies to a mark, draws it and stays beside it. Returns how long it takes until the pen begins, in seconds.
    func draw(_ job: PenJob) -> Double {
        homeward?.cancel()
        guard isShown else { return 0 }
        if !isReading { clearBubble() }
        let next = motion.departing(toDraw: job, isMotionReduced: model.isMotionReduced)
        motion = next.motion
        write(slip)
        wake()
        return next.wait
    }

    /// The voice is ahead: what it draws now has to be done in so many seconds.
    func hurry(within limit: Double) { motion = motion.hurrying(within: limit) }

    /// The same for a place that no answer is about: the companion comes back by itself, unless it is sent elsewhere before.
    func visit(_ target: CGPoint, label: String) {
        fly(to: target, label: label, isRinged: false)
        homeward = Task { [weak self] in
            // Sleeping only fails when it was cancelled, and it can end normally although the cancellation came first.
            do { try await Task.sleep(for: Self.visitLength) } catch { return }
            if !Task.isCancelled { self?.returnHome() }
        }
    }

    /// Brings the companion back to the pointer and clears its label. A message that is still being read comes along. Does nothing more when it is already there.
    func returnHome() {
        homeward?.cancel()
        let isRead = note?.stays == false && noteTimeout != nil
        if !isRead { clearBubble() }
        motion = motion.headingHome()
        // Wisp still waits for them.
        if isShown, let left = note?.afterReading { setBubble(left) }
        write(slip)
        wake()
    }

    // MARK: - Observing

    private func observe(_ state: AppState) {
        // @Published announces a value before storing it, so only the value passed in is current.
        state.$phase
            .sink { [weak self] phase in self?.phaseChanged(to: phase) }
            .store(in: &subscriptions)
        state.$notice
            .sink { [weak self, weak state] words in self?.noticeChanged(to: words.flatMap { state?.besideCompanion($0) }) }
            .store(in: &subscriptions)
        state.endNotes.sink { [weak self] in self?.noticeChanged(to: $0) }.store(in: &subscriptions)
        state.drawings.ground(under: state.speaker.paper.$slip)
            .sink { [weak self] slip, ground in
                self?.ground = ground
                self?.write(slip)
                self?.wake()
            }
            .store(in: &subscriptions)
        state.$isActing
            .sink { [weak self] isActing in
                self?.isActing = isActing
                self?.aside.isActing = isActing
            }
            .store(in: &subscriptions)
        state.$isAsking
            .sink { [weak self] in self?.model.isAsking = $0 }
            .store(in: &subscriptions)
        state.dictation.$level
            .sink { [weak self] level in self?.levelChanged(to: level) }
            .store(in: &subscriptions)
        state.dictation.$isReady
            .sink { [weak self] isReady in self?.model.isMicrophoneReady = isReady }
            .store(in: &subscriptions)
        state.trail.$marks
            .sink { [weak self] marks in
                self?.circled = marks.map(\.frame)
                self?.wake()
            }
            .store(in: &subscriptions)
        HintSparks.looks(of: state)
            .sink { [weak self] look in self?.model.sparks = look }
            .store(in: &subscriptions)
    }

    private func observeSystem() {
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.screensChanged() }
            .store(in: &subscriptions)
        NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)
            .sink { [weak self] _ in
                self?.model.isMotionReduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            }
            .store(in: &subscriptions)
    }

    private func phaseChanged(to phase: AppState.Phase) {
        model.phase = phase
        if !isActing, phase == .listening || phase == .thinking { aside.newQuestion() }
        if phase != .listening { model.level = 0 }
        if case .failed(let message) = phase {
            note = nil
            returnHome()
            show(CompanionNote(words: message))
        } else if !motion.isPerched, !(hasNotice && (phase == .idle || isActing || isReading)) {
            clearBubble()
        }
        wake()
    }

    private func noticeChanged(to next: CompanionNote?) {
        guard hasNotice || next != nil else { return }
        clearBubble()
        note = next
        if let next { show(next) }
    }

    private func levelChanged(to level: Double) {
        guard model.phase == .listening, model.level != level else { return }
        model.level = level
    }

    // MARK: - Bubble

    /// Shows a message beside the companion for as long as it takes to read. Of one that stays, a small sign is left.
    private func show(_ note: CompanionNote) {
        guard isShown else { return }
        setBubble(note.words)
        noteTimeout = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(note.readingTime))
            } catch {
                return // Cancelled: something newer took over the bubble.
            }
            // The timer can run out just before the cancellation, and then the bubble is no longer this one.
            guard !Task.isCancelled else { return }
            self?.clearBubble()
            if let left = note.afterReading { self?.setBubble(left) }
        }
    }

    /// - Parameter tint: For the name of what it points at. A message is a slip of paper.
    private func setBubble(_ text: String, tint: MarkTint? = nil) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let placement = bubblePlacement() else { return }
        model.bubble = CompanionModel.Bubble(text: trimmed, placement: placement, tint: tint)
        write(slip)
    }

    /// Puts a written slip where it hides nothing that is shown, or takes it away. What Wisp says is written without the ember, too, because nobody
    /// could hear it, and so is what somebody else has done here. The person's own words are not. It comes once a mark is drawn, or it would swing along
    /// with the pen.
    private func write(_ newest: WrittenVoice.Slip?) {
        slip = newest
        let slip = isShown || newest?.isQuestion == false || newest?.isTask == true ? newest : nil, wasWritten = model.written != nil
        aside.hasTask = slip?.isTask == true
        if slip != nil { putUp() }
        var look: WrittenSlip.Look?
        if let slip, !motion.isDrawing, !ground.isBeforeMark, let home = home(), let screen = screenFrame(near: motion.goal(home: home)) {
            let ground = ground.with(circled: circled)
            let message = model.bubble.flatMap { $0.tint == nil ? $0.text : nil }
            look = motion.look(of: slip, saying: message, home: home, in: screen, on: ground, after: model.written)
        }
        if model.written != look { model.written = look }
        guard slip == nil, !isShown else { return }
        if wasWritten { takeDownSoon() } else if leaving == nil { takeDown() }
    }

    private func takeDownSoon() {
        guard leaving == nil else { return }
        leaving = Task { [weak self] in
            // Nothing cancels this. The ember or another slip may be there by then.
            do { try await Task.sleep(for: Self.fade) } catch { return }
            guard let self else { return }
            leaving = nil
            if !isShown, model.written == nil { takeDown() }
        }
    }

    private func clearBubble() {
        noteTimeout?.cancel()
        noteTimeout = nil
        if model.bubble != nil { model.bubble = nil }
    }

    private func bubblePlacement() -> BubblePlacement? {
        guard let screen = screenFrame(near: motion.position) else { return nil }
        if case .perched(let perch) = motion.mode { return perch.placement(in: screen) }
        return BubblePlacement(beside: motion.position, in: screen)
    }

    // MARK: - Movement

    /// Mouse events need no permission, unlike keyboard events. The handlers never look at the event itself.
    private func startFollowingMouse() {
        let movement: NSEvent.EventTypeMask = [
            .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged
        ]
        let elsewhere = NSEvent.addGlobalMonitorForEvents(matching: movement) { [weak self] _ in self?.wake() }
        let inWisp = NSEvent.addLocalMonitorForEvents(matching: movement) { [weak self] event in
            self?.wake()
            return event
        }
        mouseMonitors = [elsewhere, inWisp].compactMap { $0 }
    }

    /// Starts producing frames, unless the companion is already where it belongs.
    private func wake() {
        guard isUp, let home = home(), motion.isMoving(home: home) || isSwaying else { return }
        let position = motion.position
        ticker.start(on: NSScreen.screens.first { $0.frame.contains(position) } ?? NSScreen.main)
    }

    /// Moves everything by one frame. Returns whether another frame is needed.
    private func advance(by elapsed: Double) -> Bool {
        guard isUp, let home = home() else { return false }
        let wasPerched = motion.isPerched
        motion = motion.advanced(by: elapsed, home: home, isMotionReduced: model.isMotionReduced)
        sway = motion.isPerched || sway.isMoving ? sway.advanced(by: elapsed, isOn: isSwaying) : EmberSway()
        render()
        if !wasPerched, !isReading, case .perched(let perch) = motion.mode { setBubble(perch.label, tint: perch.tint) }
        return motion.isMoving(home: home) || isSwaying || sway.isMoving
    }

    /// Not while somebody reads a slip, which would float along.
    private var isSwaying: Bool { motion.isPerched && model.phase == .speaking && model.written == nil && !model.isMotionReduced }

    private func render() {
        let place = CGPoint(x: motion.position.x, y: motion.position.y + sway.offset)
        for stage in stages { stage.place(at: place, opacity: motion.opacity) }
        let pose = CompanionModel.Pose(rotation: motion.rotation + sway.turn)
        if model.pose != pose { model.pose = pose }
        if model.isPointing != motion.isAtWork { model.isPointing = motion.isAtWork }
        if model.isDrawing != motion.isDrawing { model.isDrawing = motion.isDrawing }
        if model.spot != spot { model.spot = spot }
        if let bubble = model.bubble, let placement = bubblePlacement(), placement != bubble.placement {
            model.bubble = bubble.moved(to: placement)
        }
        if slip != nil { write(slip) }
    }

    /// The place that it points at, seen from the companion with y down.
    private var spot: CompanionModel.Spot? {
        guard case let .perched(perch) = motion.mode, let place = perch.spot else { return nil }
        return .init(offset: CGSize(width: place.x - perch.center.x, height: perch.center.y - place.y), tint: perch.tint)
    }

    private func home() -> CGPoint? {
        let pointer = NSEvent.mouseLocation
        return screenFrame(near: pointer).map { aside.place(in: $0) ?? ground.home(beside: pointer, in: $0, clearOf: circled) }
    }

    // MARK: - Screens

    private func screensChanged() {
        guard isUp, screens() != stages.map(\.frame) else { return }
        // The display link may belong to a display that is gone, and so may the element being pointed at.
        ticker.stop()
        clearBubble()
        clearStages()
        buildStages()
    }

    private func putUp() {
        guard !isUp else { return }
        buildStages()
        startFollowingMouse()
    }

    private func takeDown() {
        ticker.stop()
        mouseMonitors.forEach(NSEvent.removeMonitor)
        mouseMonitors = []
        clearStages()
    }

    private func buildStages() {
        stages = screens().map { makeStage($0, model) }
        motion = .resting(at: home() ?? motion.position)
        render()
        stages.forEach { $0.show() }
    }

    private func clearStages() {
        stages.forEach { $0.close() }
        stages = []
    }

    /// The screen that contains a point, or the closest one: a point on an outer edge belongs to no screen.
    private func screenFrame(near point: CGPoint) -> CGRect? {
        stages.map(\.frame).min { $0.distance(to: point) < $1.distance(to: point) }
    }
}
