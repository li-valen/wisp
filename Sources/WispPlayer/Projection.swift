import Foundation

/// Where a play is seen. A test has one of its own.
@MainActor
protocol PlayerScreen: AnyObject {
    /// Whether it is in a window yet.
    var isSeen: Bool { get }
    /// Pixels for a point.
    var displayScale: CGFloat { get }
    func show(_ plates: Plates)
    func show(_ print: Print)
    /// The still picture is seen again.
    func clear()
}

/// One picture makes way for another.
struct Fade: Equatable {
    let began: Double
    let seconds: Double

    /// How much of the new one is there, or nil when that is all.
    func part(at wall: Double) -> Double? {
        let part = (wall - began) / seconds
        return part < 1 ? max(0, part) : nil
    }
}

/// What a player has to remember about its frames.
struct Projection {
    weak var screen: (any PlayerScreen)?
    /// When the last frame is seen.
    var last = 0.0
    var fade: Fade?
    /// Whether the layers of the play lie on the still picture, or are about to.
    var isCovering = false
    var isTicking = false
    /// A frame is being made, and the newest one that came meanwhile waits.
    var isPrinting = false, waiting: Frame?
    var alarm: Task<Void, Never>?, clearing: Task<Void, Never>?
}

/// Frames, from the clock to the paper. No clock runs and nothing is drawn while the picture stands still.
extension StagePlayer {
    func attach(_ screen: any PlayerScreen) {
        if projection.screen !== screen { projection.screen = screen }
        screenChanged()
    }

    /// It has come into a window, or onto a display with other pixels.
    func screenChanged() {
        guard projection.screen?.isSeen == true else { return }
        if projection.isCovering {
            prepare()
            goOn()
        }
        seen()
    }

    /// The layers that stay the same are made anew. They arrive before the next frame, because everything goes through one queue.
    func prepare() {
        guard let screen = projection.screen else { return }
        desk.press.prepare(scene, scale: screen.displayScale) { [weak self] plates in
            guard let self, projection.isCovering else { return }
            guard let plates else { return cut() }  // no memory, and the still picture says it all
            projection.screen?.show(plates)
        }
    }

    func startFade(_ seconds: Double) {
        desk.press.keepLast()
        projection.fade = Fade(began: wall, seconds: seconds)
    }

    /// Shows this moment, and asks for the next one if there is one.
    func goOn() {
        desk.phaseChanged()
        paint(at: wall)
        keepTime(at: wall)
    }

    // MARK: - Over the still picture and off it

    /// The first thing on the layers is just what lies under them, so nobody sees them come.
    func coverRest() {
        projection.clearing?.cancel()
        guard !projection.isCovering, let screen = projection.screen else { return }
        projection.isCovering = true
        prepare()
        let strip = StageStrip(on: scene.room.page, face: rest.face, hovered: rest.hovered)
        let still = Frame(picture: scene, time: scene.length, captionTime: scene.length, strip: strip, lit: rest.lit)
        desk.press.print(still, scale: screen.displayScale) { _ in }
    }

    func uncoverRest(after seconds: Double) {
        projection.clearing?.cancel()
        projection.clearing = clock.after(seconds) { [weak self] in self?.clearScreen() }
    }

    func clearScreen() {
        guard !show.isOpen, projection.isCovering else { return }
        projection.clearing?.cancel()
        (projection.isCovering, projection.fade, projection.waiting) = (false, nil, nil)
        keepTime(at: wall)
        projection.screen?.clear()
        desk.press.clear()
    }

    // MARK: - One frame

    private func tick(at wall: Double) {
        projection.last = max(projection.last, wall)
        let wasOpen = show.isOpen
        show = show.advanced(to: wall, along: desk.voice)
        if wasOpen, !show.isOpen { return close(isThere: true) }
        desk.phaseChanged()
        paint(at: wall)
        keepTime(at: wall)
    }

    private func frame(at wall: Double) -> Frame {
        Frame(
            picture: scene, time: show.time(at: wall), captionTime: show.captionTime(at: wall), strip: strip,
            lit: lit, arrival: projection.fade?.part(at: wall)
        )
    }

    private func paint(at wall: Double) {
        guard projection.isCovering else { return }
        projection.last = max(projection.last, wall)
        let frame = frame(at: wall)
        if frame.arrival == nil { projection.fade = nil }
        if projection.isPrinting { projection.waiting = frame } else { print(frame) }
    }

    private func print(_ frame: Frame) {
        guard let screen = projection.screen else { return }
        (projection.isPrinting, projection.waiting) = (true, nil)
        desk.press.print(frame, scale: screen.displayScale) { [weak self] print in self?.printed(print, of: frame) }
    }

    private func printed(_ print: Print?, of frame: Frame) {
        projection.isPrinting = false
        guard projection.isCovering else { return }
        if let print {
            projection.screen?.show(print)
            if let next = projection.waiting { self.print(next) }
        } else {
            // All buffers are in use. The last frame of all must not get lost.
            let next = projection.waiting ?? frame
            _ = clock.after(MotionDesk.retry) { [weak self] in if self?.projection.isPrinting == false { self?.print(next) } }
        }
    }

    // MARK: - Time

    private func keepTime(at wall: Double) {
        guard show.needsFrames || projection.fade != nil else {
            if projection.isTicking {
                projection.isTicking = false
                clock.stop()
            }
            return waitForPicture(at: wall)
        }
        guard !projection.isTicking else { return }
        projection.isTicking = true
        clock.start(on: projection.screen as? MovingScreen) { [weak self] in self?.tick(at: $0) }
        // No frame comes while nobody can see the window. It is over all the same.
        projection.alarm?.cancel()
        projection.alarm = clock.after((show.isRunning ? show.untilEnd(at: wall) : 0) + 1) { [weak self] in
            guard let self, projection.isTicking else { return }
            projection.isTicking = false
            tick(at: self.wall)
        }
    }

    /// The next still picture takes the place of this one.
    private func waitForPicture(at wall: Double) {
        projection.alarm?.cancel()
        projection.alarm = show.untilNextPicture(at: wall).map { left in
            clock.after(left) { [weak self] in
                self?.startFade(MotionDesk.pictureFade)
                self?.tick(at: self?.wall ?? 0)
            }
        }
    }
}
