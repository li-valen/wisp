import AppKit
import Combine
import WispVisuals

/// Everything that moves on Wisp's boards, and only one of it at a time. It has the one clock and the one press for the ink of all frames,
/// and it knows how far the voice is.
///
///     desk.answerBegins()                              // a question goes out
///     desk.show(scene, for: board.id, .arrived)        // for every line of the stream
///     desk.voiceReached(place)                         // after each sentence
///     desk.answerEnded(); desk.voiceEnded()            // all of it is here, and all of it was heard
///     desk.hold(); desk.letGo()                        // somebody talks in the middle of the answer, which may go on
///     desk.quiet()                                     // Escape, a new question
@MainActor
public final class MotionDesk: ObservableObject {
    /// The finished picture is seen for at least so long before anything moves by itself.
    static let firstLook = 0.5
    /// How long the layers of a play stay after it, and how long clicks are left alone that were meant for what was there before.
    static let settling = 0.35
    /// The pointer rests on the picture for so long before that holds it.
    static let dwell = 0.15
    /// And it holds it for no longer than this. A hand that was put down on the desk must not stop a play for good.
    static let longestHold = 2.0
    static let pictureFade = 0.2
    static let retry = 0.01
    static let regret = 3.0
    /// So long after a question has begun, "pause" can still mean what moved then.
    static let memory = 10.0

    /// Whether anything moves or is paused.
    @Published public private(set) var isOpen = false
    /// Whether anything moves by itself, or waits for the voice. Escape then ends that before it closes a board. What was paused can stay so for an hour,
    /// and the app in front needs that key.
    @Published public private(set) var isMoving = false
    public var setting: () -> MotionSetting = { .automatic }
    public var reducesMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    /// Asks Claude how a stage moves. Returns false when that is not possible now.
    public var onWantsSteps: ((UUID) -> Bool)?

    /// How far the voice is in the answer. At its end when nobody speaks.
    public private(set) var voice = VoicePlace.end
    /// Whether more lines may come.
    public private(set) var isAnswering = false
    /// Whether the answer waits, and everything on the boards with it.
    private(set) var isHeld = false

    let clock: any PlayerClock
    let press = FramePress()
    private var players: [UUID: StagePlayer] = [:]
    /// Whose turn it is, and whose layers lie on a still picture. That can take a moment longer.
    private var current: (any Performer)?
    private weak var covering: StagePlayer?
    private var planeEndedAt = -Double.infinity

    public convenience init() { self.init(clock: DisplayClock()) }

    init(clock: any PlayerClock) { self.clock = clock }

    // MARK: - The boards

    public func player(for id: UUID) -> StagePlayer? { players[id] }

    /// A stage is on a board, or has more on it now.
    @discardableResult
    public func show(_ scene: StageScene, for id: UUID, _ occasion: MotionChoice.Occasion) -> StagePlayer {
        let player = players[id] ?? StagePlayer(scene, id: id, desk: self)
        players[id] = player
        player.receive(scene, occasion)
        return player
    }

    /// The boards that are open. What was on the others is over.
    public func keep(_ open: [UUID]) {
        for (id, player) in players where !open.contains(id) {
            player.quiet()
            player.clearScreen()
            players[id] = nil
        }
        if let plane, !open.contains(plane.id) { endPlane() }
    }

    // MARK: - The answer and the voice

    /// - Parameter isToldAlong: Whether somebody says it. Otherwise nothing waits for a word, and what is there already is not begun anew.
    public func answerBegins(isToldAlong: Bool = true) {
        (isAnswering, isHeld) = (true, false)
        guard isToldAlong else { return }
        voice = .start
        players.values.forEach { $0.answerBegins() }
    }

    /// All lines are here. The voice may still have a lot to say.
    public func answerEnded() {
        isAnswering = false
        players.values.forEach { $0.refresh() }
    }

    /// Everything up to this place was heard, or read where nobody could hear it.
    public func voiceReached(_ place: VoicePlace) {
        guard place > voice else { return }
        voice = place
        if !isHeld { players.values.forEach { $0.voiceMoved() } }
    }

    public func voiceEnded() { voiceReached(.end) }

    /// The answer waits, because somebody has begun to talk and it may go on. What moves stops where it is, and nothing begins. Wisp's plane is over in
    /// a moment, so that one runs through.
    public func hold() {
        guard !isHeld else { return }
        isHeld = true
        players.values.forEach { $0.holdAlong() }
    }

    /// Nobody asked for anything else.
    public func letGo() {
        guard isHeld else { return }
        isHeld = false
        players.values.forEach { $0.goOnAlong() }
    }

    /// Ends what moves, and nothing begins by itself until the next answer. Returns whether anything did move.
    @discardableResult
    public func quiet() -> Bool {
        let wasOpen = isOpen
        (voice, isAnswering, isHeld) = (.end, false, false)
        players.values.forEach { $0.quiet() }
        if plane != nil { planeEndedAt = clock.now }
        endPlane()
        return wasOpen
    }

    /// Ends only what moves now, because the answer goes on: what it still brings waits for its words. Returns whether anything did move.
    @discardableResult
    public func endMoving() -> Bool {
        let wasOpen = isOpen
        players.values.forEach { $0.end() }
        if plane != nil { planeEndedAt = clock.now }
        endPlane()
        return wasOpen
    }

    /// Whether "pause" means something here. Whoever says it has ended the movement by beginning to talk.
    public var mayFreeze: Bool { plane != nil || clock.now - planeEndedAt < Self.memory || players.values.contains(where: \.mayFreeze) }

    /// Pauses what moves, or opens it again where it was. A plane is over in a moment and stays at its end.
    public func freeze() { players.values.first(where: \.mayFreeze)?.freeze() }

    // MARK: - One at a time

    /// A plane moves by itself, see `SheetView`. While it does, nothing else may.
    /// - Parameters:
    ///   - begin: Starts it from its start.
    ///   - end: Shows the end of its movement at once.
    public func planeBegins(_ id: UUID, seconds: Double, begin: () -> Void = {}, end: @escaping () -> Void) {
        let turn = PlaneTurn(id: id, onEnd: end)
        take(turn)
        begin()
        finish(turn, after: seconds)
    }

    /// A plane has come. Like every other board it is there as the finished picture first, and moves after a moment. Whatever ends a movement also ends
    /// this one before it has begun.
    public func planeArrives(_ id: UUID, seconds: Double, begin: @escaping () -> Void, end: @escaping () -> Void) {
        let turn = PlaneTurn(id: id, onEnd: end)
        take(turn)
        turn.isOver = clock.after(Self.firstLook) { [weak self, weak turn] in
            guard let self, let turn, current === turn else { return }
            begin()
            finish(turn, after: seconds)
        }
    }

    private func finish(_ turn: PlaneTurn, after seconds: Double) {
        turn.isOver = clock.after(seconds) { [weak self, weak turn] in
            if let turn { self?.leaveTurn(turn) }
        }
    }

    /// Ends the movement of this board. Returns false if it does not move.
    @discardableResult
    public func end(_ id: UUID) -> Bool {
        guard plane?.id == id else { return players[id]?.end() ?? false }
        endPlane()
        return true
    }

    private var plane: PlaneTurn? { current as? PlaneTurn }
    /// The board on which something moves or is paused.
    public var openID: UUID? { plane?.id ?? (current as? StagePlayer)?.id }

    private func endPlane() {
        guard let plane else { return }
        plane.end()
        leaveTurn(plane)
    }

    func takeTurn(_ player: StagePlayer) {
        if let covering, covering !== player { covering.cut() }
        covering = player
        take(player)
    }

    private func take(_ next: any Performer) {
        if let current, current !== next { current.end() }
        current = next
        if !isOpen { isOpen = true }
        phaseChanged()
    }

    func leaveTurn(_ performer: any Performer) {
        guard current === performer else { return }
        current = nil
        isOpen = false
        phaseChanged()
    }

    /// The one whose turn it is was paused, or goes on.
    func phaseChanged() {
        let now = plane != nil || (current as? StagePlayer)?.show.isUnderWay == true
        if now != isMoving { isMoving = now }
    }

    // MARK: - What to do about a movement

    func choice(for reel: Reel, _ occasion: MotionChoice.Occasion) -> MotionChoice {
        MotionChoice(BoardMotion(reel), occasion, setting: setting(), reducesMotion: reducesMotion())
    }

    /// Call it when the setting was changed in the panel.
    public func settingChanged() {
        if setting() == .never { quiet() }
        players.values.forEach { $0.refresh() }
    }

    func askForSteps(of id: UUID) -> Bool { onWantsSteps?(id) ?? false }

    /// Claude did not say how it moves.
    public func stepsFailed(_ id: UUID) { players[id]?.stepsFailed() }

    /// Another board has taken its place, so this one has its button back.
    public func stepsNotWanted(_ id: UUID) { players[id]?.stepsNotWanted() }
}

/// Something that moves. When another one begins, or somebody has seen enough, it ends on its finished picture.
@MainActor
protocol Performer: AnyObject {
    @discardableResult func end() -> Bool
}

extension StagePlayer: Performer {}

/// Wisp's plane while it moves.
@MainActor
final class PlaneTurn: Performer {
    let id: UUID
    var isOver: Task<Void, Never>?
    private let onEnd: () -> Void

    init(id: UUID, onEnd: @escaping () -> Void) { (self.id, self.onEnd) = (id, onEnd) }

    @discardableResult
    func end() -> Bool {
        isOver?.cancel()
        onEnd()
        return true
    }
}
