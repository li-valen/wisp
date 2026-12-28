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
    private var isShown = false
    private var mouseMonitors: [Any] = []
    private var subscriptions: Set<AnyCancellable> = []
    private var noteTimeout: Task<Void, Never>?
    private var homeward: Task<Void, Never>?
    /// Whether the bubble has something that Wisp said by itself. It stays for as long as it takes to read, also when the voice is done.
    private var hasNotice = false
    /// While Wisp acts, the companion flies from step to step, and what it has to say comes along. The names of the buttons wait until that was
    /// read: nobody misses one, and "press Esc twice" would be gone at once.
    private var isActing = false
    private var isReading: Bool { isActing && hasNotice && noteTimeout != nil }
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
        model.isMotionReduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        observe(state)
        observeSystem()
    }

    // MARK: - Commands

    func show() {
        guard !isShown else { return }
        isShown = true
        buildStages()
        startFollowingMouse()
        if case .failed(let message) = model.phase { showNote(message) }
    }

    func hide() {
        guard isShown else { return }
        isShown = false
        ticker.stop()
        homeward?.cancel()
        mouseMonitors.forEach(NSEvent.removeMonitor)
        mouseMonitors = []
        clearBubble()
        clearStages()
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
            .sink { [weak self, paper = state.speaker.paper] words in self?.noticeChanged(to: words.flatMap { paper.hasSaid($0) ? nil : $0 }) }
            .store(in: &subscriptions)
        state.drawings.ground(under: state.speaker.paper.$slip)
            .sink { [weak self] slip, ground in
                self?.ground = ground
                self?.write(slip)
                self?.wake()
            }
            .store(in: &subscriptions)
        state.$isActing
            .sink { [weak self] isActing in self?.isActing = isActing }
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
            hasNotice = false
            returnHome()
            showNote(message)
        } else if !motion.isPerched, !(hasNotice && (phase == .idle || isActing)) {
            clearBubble()
        }
    }

    private func noticeChanged(to words: String?) {
        guard hasNotice || words != nil else { return }
        clearBubble()
        hasNotice = words != nil
        if let words { showNote(words) }
    }

    private func levelChanged(to level: Double) {
        guard model.phase == .listening, model.level != level else { return }
        model.level = level
    }

    // MARK: - Bubble

    /// Shows a message beside the companion for as long as it takes to read.
    private func showNote(_ message: String) {
        guard isShown else { return }
        setBubble(message)
        noteTimeout = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(Self.readingTime(for: message)))
            } catch {
                return // Cancelled: something newer took over the bubble.
            }
            // The timer can run out just before the cancellation, and then the bubble is no longer this one.
            guard !Task.isCancelled else { return }
            self?.clearBubble()
        }
    }

    private static func readingTime(for text: String) -> Double {
        min(max(1.5 + Double(text.count) * 0.06, 3), 9)
    }

    private func setBubble(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let placement = bubblePlacement() else { return }
        model.bubble = CompanionModel.Bubble(text: trimmed, placement: placement)
        write(model.written?.slip)
    }

    /// Puts a written slip where it hides nothing that is shown, or takes it away.
    private func write(_ slip: WrittenVoice.Slip?) {
        var look: WrittenSlip.Look?
        if let slip, let home = home(), let screen = screenFrame(near: motion.goal(home: home)) {
            let ground = ground.with(circled: circled)
            look = motion.look(of: slip, saying: model.bubble?.text, home: home, in: screen, on: ground, after: model.written)
        }
        if model.written != look { model.written = look }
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
        guard isShown, let home = home(), motion.isMoving(home: home) else { return }
        let position = motion.position
        ticker.start(on: NSScreen.screens.first { $0.frame.contains(position) } ?? NSScreen.main)
    }

    /// Moves everything by one frame. Returns whether another frame is needed.
    private func advance(by elapsed: Double) -> Bool {
        guard isShown, let home = home() else { return false }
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
        return screenFrame(near: pointer).map { ground.home(beside: pointer, in: $0, clearOf: circled) }
    }

    // MARK: - Screens

    private func screensChanged() {
        guard isShown, screens() != stages.map(\.frame) else { return }
        // The display link may belong to a display that is gone, and so may the element being pointed at.
        ticker.stop()
        clearBubble()
        clearStages()
        buildStages()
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

// MARK: - Windows

/// One screen's transparent, click-through window. The small companion view moves around inside it.
@MainActor
private final class OverlayStage: CompanionStage {
    let frame: CGRect
    private let panel: NSPanel
    private let canvas: NSView
    private let companion: NSHostingView<CompanionView>

    init(frame: CGRect, model: CompanionModel) {
        self.frame = frame
        canvas = NSView(frame: CGRect(origin: .zero, size: frame.size))
        canvas.wantsLayer = true
        companion = NSHostingView(rootView: CompanionView(model: model))
        companion.sizingOptions = []
        // Without this the menu bar and the notch would push the companion away from its spot.
        companion.safeAreaRegions = []
        companion.setFrameSize(CompanionMetrics.stageSize)
        panel = .clear(frame: frame, level: .companion, isClickThrough: true)
        panel.contentView = canvas
        panel.setFrame(frame, display: false)
    }

    func show() { panel.orderFrontRegardless() }

    func close() {
        companion.removeFromSuperview()
        panel.close()
    }

    func place(at center: CGPoint, opacity: Double) {
        let reach = CompanionMetrics.auraRadius
        guard frame.insetBy(dx: -reach, dy: -reach).contains(center) else {
            if companion.superview != nil { companion.removeFromSuperview() }
            return
        }
        companion.setFrameOrigin(CGPoint(
            x: center.x - frame.minX - CompanionMetrics.stageSize.width / 2,
            y: center.y - frame.minY - CompanionMetrics.stageSize.height / 2
        ))
        if companion.alphaValue != opacity { companion.alphaValue = opacity }
        if companion.superview == nil { canvas.addSubview(companion) }
    }
}

// MARK: - Frames

/// Calls back once per display refresh until the callback returns false.
@MainActor
private final class FrameTicker: NSObject {
    /// Longer gaps, such as after the display slept, count as this much time so that nothing jumps.
    private static let longestFrame = 0.05

    private let onFrame: (Double) -> Bool
    private var link: CADisplayLink?
    private var previousFrame: CFTimeInterval?

    init(onFrame: @escaping (Double) -> Bool) {
        self.onFrame = onFrame
    }

    func start(on screen: NSScreen?) {
        guard link == nil, let screen else { return }
        let newLink = screen.displayLink(target: self, selector: #selector(step))
        newLink.add(to: .main, forMode: .common)
        link = newLink
    }

    func stop() {
        link?.invalidate()
        link = nil
        previousFrame = nil
    }

    @objc private func step(_ link: CADisplayLink) {
        let elapsed = previousFrame.map { link.targetTimestamp - $0 } ?? link.duration
        previousFrame = link.targetTimestamp
        if !onFrame(min(max(elapsed, 0), Self.longestFrame)) { stop() }
    }
}
