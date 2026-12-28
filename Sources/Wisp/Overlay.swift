import AppKit
import Combine
import SwiftUI
import WispCore

/// Draws the companion on top of every screen, next to the pointer or beside an element it was sent to.
///
/// Frames are only produced while something moves: mouse events start the display link and it stops once the companion
/// has settled, so a still pointer costs nothing.
@MainActor
final class Overlay {
    private let model = CompanionModel()
    private var motion: CompanionMotion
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
    private var isReading: Bool { isActing && hasNotice && (noteTimeout != nil || note?.stays == true) }
    /// While Wisp works, or somebody else has it work.
    private let aside: CompanionAside
    /// In points. A flight this short is not worth waiting for.
    private static let nearby = 6.0
    /// The way there, and long enough to see where it is.
    private static let visitLength: Duration = .seconds(4)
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
        write(model.written?.slip)
        render()  // a sentence that is being read stays, beside the pointer
    }

    /// Sends the companion to a point on the desktop, in AppKit global coordinates, where it shows `label`.
    /// A point that is on no screen is moved to the edge of the closest one.
    /// - Parameter limit: The longest the flight may take, in seconds, when something waits for it.
    /// - Returns: How long it takes. 0 when nothing can be seen flying: the companion is hidden, is there already, or only fades.
    @discardableResult
    func fly(to target: CGPoint, label: String, within limit: Double = .infinity) -> Double {
        homeward?.cancel()
        guard isShown, target.x.isFinite, target.y.isFinite, let screen = screenFrame(near: target) else { return 0 }
        if !isReading { clearBubble() }
        let perch = Perch(target: screen.nearestPoint(to: target), label: label, screen: screen)
        let way = hypot(perch.center.x - motion.position.x, perch.center.y - motion.position.y)
        let flight = FlightPath(from: motion.position, to: perch.center, within: limit)
        motion = motion.departing(for: perch, within: limit)
        wake()
        return model.isMotionReduced || way <= Self.nearby ? 0 : flight.duration
    }

    /// The same for a place that no answer is about: the companion comes back by itself, unless it is sent elsewhere before.
    func visit(_ target: CGPoint, label: String) {
        fly(to: target, label: label)
        homeward = Task { [weak self] in
            // Sleeping only fails when it was cancelled, and it can end normally although the cancellation came first.
            do { try await Task.sleep(for: Self.visitLength) } catch { return }
            if !Task.isCancelled { self?.returnHome() }
        }
    }

    /// Brings the companion back to the pointer and clears its label. Does nothing more when it is already there.
    func returnHome() {
        homeward?.cancel()
        clearBubble()
        motion = motion.headingHome()
        // Wisp still waits for them.
        if isShown, let left = note?.afterReading { setBubble(left) }
        wake()
    }

    // MARK: - Observing

    private func observe(_ state: AppState) {
        // @Published announces a value before storing it, so only the value passed in is current.
        state.$phase
            .sink { [weak self] phase in self?.phaseChanged(to: phase) }
            .store(in: &subscriptions)
        state.$notice
            // What stands on a written slip already is not shown twice.
            .sink { [weak self, weak state, paper = state.speaker.paper] words in
                let stays = state?.isWaitNoticeShown ?? false
                self?.noticeChanged(to: words.flatMap { paper.hasSaid($0) ? nil : CompanionNote(words: $0, stays: stays) })
            }
            .store(in: &subscriptions)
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
        if phase != .listening { model.level = 0 }
        if case .failed(let message) = phase {
            note = nil
            returnHome()
            show(CompanionNote(words: message))
        } else if !motion.isPerched, !(hasNotice && (phase == .idle || isActing)) {
            clearBubble()
        }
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

    private func setBubble(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let placement = bubblePlacement() else { return }
        model.bubble = CompanionModel.Bubble(text: trimmed, placement: placement)
        write(model.written?.slip)
    }

    /// Puts a written slip where it hides nothing that is shown, or takes it away. What Wisp says is written without the ember, too, because nobody
    /// could hear it, and so is what somebody else has done here. The person's own words are not.
    private func write(_ slip: WrittenVoice.Slip?) {
        let slip = isShown || slip?.isQuestion == false || slip?.isTask == true ? slip : nil, wasWritten = model.written != nil
        aside.hasTask = slip?.isTask == true
        if slip != nil { putUp() }
        var look: WrittenSlip.Look?
        if let slip, let home = home(), let screen = screenFrame(near: motion.goal(home: home)) {
            let ground = ground.with(circled: circled)
            look = motion.look(of: slip, saying: model.bubble?.text, home: home, in: screen, on: ground, after: model.written)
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
        if case .perched(let perch) = motion.mode { return perch.placement }
        return screenFrame(near: motion.position).map { BubblePlacement(beside: motion.position, in: $0) }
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
        guard isUp, let home = home(), motion.isMoving(home: home) else { return }
        let position = motion.position
        ticker.start(on: NSScreen.screens.first { $0.frame.contains(position) } ?? NSScreen.main)
    }

    /// Moves everything by one frame. Returns whether another frame is needed.
    private func advance(by elapsed: Double) -> Bool {
        guard isUp, let home = home() else { return false }
        let wasPerched = motion.isPerched
        motion = motion.advanced(by: elapsed, home: home, isMotionReduced: model.isMotionReduced)
        render()
        if !wasPerched, !isReading, case .perched(let perch) = motion.mode { setBubble(perch.label) }
        return motion.isMoving(home: home)
    }

    private func render() {
        for stage in stages { stage.place(at: motion.position, opacity: motion.opacity) }
        let pose = CompanionModel.Pose(rotation: motion.rotation)
        if model.pose != pose { model.pose = pose }
        if model.isPointing != motion.isPerched { model.isPointing = motion.isPerched }
        if let bubble = model.bubble, let placement = bubblePlacement(), placement != bubble.placement {
            model.bubble = bubble.moved(to: placement)
        }
        if let written = model.written { write(written.slip) }
    }

    private func home() -> CGPoint? {
        let pointer = NSEvent.mouseLocation
        return screenFrame(near: pointer).map { aside.isOn ? CompanionMotion.aside(in: $0) : ground.home(beside: pointer, in: $0, clearOf: circled) }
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

private extension CGRect {
    func nearestPoint(to point: CGPoint) -> CGPoint {
        CGPoint(x: min(max(point.x, minX), maxX), y: min(max(point.y, minY), maxY))
    }

    func distance(to point: CGPoint) -> Double {
        if contains(point) { return 0 }
        let nearest = nearestPoint(to: point)
        // On a far edge the distance is 0 as well, but the screen that really contains the point has to win.
        return max(hypot(point.x - nearest.x, point.y - nearest.y), .leastNonzeroMagnitude)
    }
}
