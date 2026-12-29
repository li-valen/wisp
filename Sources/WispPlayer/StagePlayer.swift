import Combine
import Foundation
import WispCanvas
import WispVisuals

/// Plays one stage. The still picture is always complete, and everything in here only lies on top of it for a while. So stopping, a lost
/// connection and an error all look the same: the finished picture is there.
///
/// `Show` says what is on the paper at a moment, `FramePress` makes the ink of it, and `MotionDesk` sees to it that only one plays.
@MainActor
public final class StagePlayer: ObservableObject {
    /// What lies under the play, and all there is when nothing plays. It changes when something begins or ends, never with a frame.
    public struct Rest: Equatable, Sendable {
        public internal(set) var face = StripFace.bare
        var hovered: StripButton?
        /// What the voice points at.
        var lit: String?

        public init() {}
    }

    /// Whether it plays by itself during the answer that is being given.
    enum Turn: Equatable {
        case open
        /// Waits for the words before this step, with the finished picture on the paper.
        case due(Int)
        case taken
        /// Somebody stopped it.
        case refused
    }

    @Published public private(set) var scene: StageScene
    @Published public private(set) var rest = Rest()
    /// The step at which somebody left the play, for the next question. Nil once it was seen to its end.
    public private(set) var leftAt: Int?

    let id: UUID
    unowned let desk: MotionDesk
    var show: Show
    var pointer = Pointer()
    var projection = Projection()

    private var turn = Turn.open
    private var isAsking = false
    /// It says for a moment that the steps did not come.
    private var isSorry = false
    private var wasOpened = false
    /// What the voice pointed at in the answer before. Its places mean nothing in this one.
    private var hasOldLight = false
    /// Where it was when the last question ended it, and when that was.
    private var interrupted: (show: Show, at: Double)?
    /// When the board was seen first.
    private var seenAt: Double?
    private var look: Task<Void, Never>?

    init(_ scene: StageScene, id: UUID, desk: MotionDesk) {
        (self.scene, self.id, self.desk) = (scene, id, desk)
        show = Show(scene.reel)
    }

    var clock: any PlayerClock { desk.clock }
    /// Never before the last frame, or a click would wind the picture back by a hair.
    var wall: Double { max(clock.now, projection.last) }
    private var reel: Reel { scene.reel }

    public var isOpen: Bool { show.isOpen }
    /// Where it stands still on its way, for a picture of what is seen. Nil while it moves, and when the finished picture is there.
    public var pausedAt: Double? { show.phase == .paused ? show.time(at: wall) : nil }
    /// Whether the card has its button.
    public var isOffered: Bool { BoardMotion(reel).isOffered && desk.setting() != .never }

    // MARK: - What the answer does

    /// The stage has more on it, or it came back from the shelf.
    func receive(_ next: StageScene, _ occasion: MotionChoice.Occasion) {
        let known = reel.beats.count
        if next != scene {
            (scene, hasOldLight) = (next, false)
            // The seats of its names during a play take a while to find, and nobody should have to wait for that.
            if next.length > 0 { Task.detached(priority: .utility) { next.getReady() } }
        }
        let isAwaited = isAsking && reel.length > 0
        switch (desk.choice(for: reel, occasion), turn) {
        case (.play, .open): turn = .due(0)
        case (.play, .taken) where reel.beats.count > known && !show.isOpen: turn = .due(known)
        default: break
        }
        if show.isOpen {
            show = show.continuing(in: reel, at: wall)
            prepare()
            show.isOpen ? goOn() : close()  // another board began under the same title
        }
        beginIfDue()
        refresh()
        guard isAwaited else { return }
        isAsking = false
        play()
    }

    /// The voice has said more, or nobody speaks any more.
    func voiceMoved() {
        beginIfDue()
        if show.phase == .waiting {
            show = show.advanced(to: wall, along: desk.voice)
            if show.isRunning { goOn() }
        }
        refresh()
    }

    /// The answer waits, see `MotionDesk.hold()`.
    func holdAlong() {
        guard show.isRunning else { return }
        show = show.held(at: wall)
        goOn()
    }

    func goOnAlong() {
        if show.isHeld {
            show = show.letGo(at: wall, along: desk.voice)
            goOn()
        }
        voiceMoved()
    }

    /// The question has gone out, with the step at which it was left.
    func answerBegins() { (turn, isAsking, isSorry, hasOldLight, interrupted, leftAt) = (.open, false, false, true, nil, nil) }

    /// Nothing begins by itself any more until the next answer, and what plays is over.
    func quiet() {
        (turn, isAsking, isSorry) = (.refused, false, false)
        if show.isOpen { interrupted = (show.paused(at: wall), wall) }
        look?.cancel()
        end()
        refresh()
    }

    /// The card is on the screen now.
    func seen() {
        if seenAt == nil { seenAt = wall }
        beginIfDue()
    }

    private func beginIfDue() {
        guard !desk.isHeld, case let .due(step) = turn, reel.beats.indices.contains(step), reel.beats[step].step.cue <= desk.voice, let seenAt else { return }
        let left = seenAt + MotionDesk.firstLook - wall
        guard left <= 0 else {
            look?.cancel()
            return look = clock.after(left) { [weak self] in self?.beginIfDue() }
        }
        turn = .taken
        pointer.isUnasked = true
        open(step == 0 ? fresh().begun(at: wall, along: desk.voice) : show.continuing(in: reel, at: wall + Show.fade))
    }

    // MARK: - What somebody does

    /// From the start, or from where it was paused. Without steps it asks for them first.
    public func play() {
        guard reel.length > 0 else { return ask() }
        pointer.isUnasked = false
        if turn.isDue { turn = .taken }
        if show.startsOver { return open((show.isOpen ? show : fresh()).played(at: wall, along: desk.voice)) }
        show = show.played(at: wall, along: desk.voice)
        goOn()
    }

    /// From the start, wherever it is.
    public func replay() {
        if show.isOpen { show = show.closed() }
        play()
    }

    /// From the start, slower or faster than the last time. Whoever asks for that has missed something, or has seen enough of it.
    public func replay(slower: Bool) {
        show = show.going(show.speed.step(slower: slower), at: wall)
        replay()
    }

    public func pause() {
        show = show.paused(at: wall)
        goOn()
    }

    /// Whether it moves, or did when a question ended it a moment ago.
    var mayFreeze: Bool { show.isOpen || interrupted.map { wall - $0.at < MotionDesk.memory && !$0.show.startsOver } ?? false }

    /// Pauses it, or opens it again where it was.
    func freeze() {
        guard mayFreeze else { return }
        if show.isOpen { pause() } else if let interrupted { open(interrupted.show) }
    }

    /// What the button does.
    public func toggle() { show.isRunning || show.phase == .waiting ? pause() : play() }

    /// What the button is called now, for VoiceOver.
    public var playName: String { (wasOpened ? StripFace.Offer.again : desk.reducesMotion() ? .steps : .animation).words }

    /// Ends on the finished picture. Returns false if there was nothing else.
    @discardableResult
    public func end() -> Bool {
        guard show.isOpen else { return false }
        leftAt = reel.beats.last { $0.start <= show.time(at: wall) }?.index
        // Steps that still come must not begin it again.
        turn = .refused
        show = show.closed()
        close()
        return true
    }

    /// The same without the short way there, because another one begins.
    func cut() {
        end()
        clearScreen()
    }

    private func ask() {
        guard !isAsking else { return }
        isAsking = desk.askForSteps(of: id)
        isAsking ? refresh() : beSorry()
    }

    /// Nobody could say how it moves. When the question for it was ended meanwhile, nothing has failed.
    func stepsFailed() { if isAsking { beSorry() } }

    /// Nobody waits for them any more, and nothing has failed.
    func stepsNotWanted() {
        guard isAsking else { return }
        isAsking = false
        refresh()
    }

    /// The button is there again after a moment.
    private func beSorry() {
        (isAsking, isSorry) = (false, true)
        refresh()
        look?.cancel()
        look = clock.after(MotionDesk.regret) { [weak self] in
            self?.isSorry = false
            self?.refresh()
        }
    }

    // MARK: - Opening and closing

    /// With Reduce Motion the same steps are still pictures.
    private func fresh() -> Show { Show(reel, isStill: desk.reducesMotion()).going(show.speed, at: wall) }

    /// Shows the finished picture on the layers of the play first, and lets it make way for the start.
    private func open(_ next: Show) {
        guard projection.screen?.isSeen == true else { return }
        desk.takeTurn(self)
        coverRest()
        show = next
        (wasOpened, leftAt, interrupted, pointer.mayHold, pointer.changedAt) = (true, nil, nil, !pointer.isOver, wall)
        startFade(Show.fade)
        goOn()
    }

    /// The finished picture comes back. The layers stay a moment longer, until what lies under them has settled.
    /// - Parameter isThere: The last frame is that picture already, so nothing has to make way for it. Mixing the two would only cost a frame.
    func close(isThere: Bool = false) {
        desk.leaveTurn(self)
        pointer.changedAt = wall
        refresh()
        if !isThere { startFade(Show.fade) }
        goOn()
        uncoverRest(after: MotionDesk.settling)
    }

    // MARK: - The strip

    var strip: StageStrip { StageStrip(on: scene.room.page, face: show.isOpen ? .controls(controls) : restingFace, hovered: pointer.hovered) }

    private var controls: StripFace.Controls {
        .init(isRunning: show.phase != .paused, part: show.part(at: projection.last), ticks: show.ticks, speed: show.speed)
    }

    private var restingFace: StripFace {
        if isAsking { return .asking }
        if isSorry { return .failed }
        guard !turn.isDue, case let .offer(needsSteps) = desk.choice(for: reel, .none) else { return .bare }
        // They may be on their way in the same answer.
        if needsSteps, desk.isAnswering { return .bare }
        return .offer(wasOpened ? .again : desk.reducesMotion() ? .steps : .animation)
    }

    /// What the voice points at.
    var lit: String? { hasOldLight ? nil : reel.stage.focused(at: desk.voice) }

    /// What lies under the play. While that is open nobody sees its strip, so it stays as it is.
    func refresh() {
        var next = rest
        next.lit = lit
        if !show.isOpen { (next.face, next.hovered) = (restingFace, pointer.hovered) }
        if next != rest { rest = next }
        desk.phaseChanged()
    }
}

extension StagePlayer.Turn {
    var isDue: Bool { if case .due = self { return true } else { return false } }
}
