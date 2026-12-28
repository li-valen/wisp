import CoreGraphics
import Foundation
import WispVisuals

/// What the pointer has to do with a play.
struct Pointer {
    var hovered: StripButton?
    /// On the picture, and not on the strip under it.
    var isOver = false
    /// Only what somebody started can be held. What began by itself runs through, wherever the pointer happens to be. And a pointer that was there when it
    /// began holds nothing, or a click on the paper would stop what it starts.
    var mayHold = true
    var isUnasked = false
    var isScrubbing = false
    /// When what is under the pointer changed last by itself.
    var changedAt = -Double.infinity
    var dwelling: Task<Void, Never>?
}

/// The pointer on the sheet. Places are in points from its top left corner.
extension StagePlayer {
    /// Nil when it has left the card.
    public func pointerMoved(to place: CGPoint?) {
        let hovered = place.flatMap { strip.button(at: $0) }
        if hovered != pointer.hovered, !pointer.isScrubbing {
            pointer.hovered = hovered
            if show.isOpen, !projection.isTicking { goOn() }
            refresh()
        }
        pointer.isOver = place.map(isOnPicture) ?? false
        guard pointer.isOver else { return letGo() }
        guard pointer.mayHold, !pointer.isUnasked, show.isRunning else { return }
        // It has to come to rest. Whoever only crosses the picture holds nothing.
        pointer.dwelling?.cancel()
        pointer.dwelling = clock.after(MotionDesk.dwell) { [weak self] in self?.hold() }
    }

    private func isOnPicture(_ place: CGPoint) -> Bool {
        let page = scene.room.page
        return CGRect(x: 0, y: 0, width: page.size.width, height: page.foot.minY).contains(place)
    }

    private func hold() {
        pointer.dwelling = nil
        guard pointer.isOver, pointer.mayHold, show.isRunning else { return }
        show = show.held(at: wall)
        goOn()
        pointer.dwelling = clock.after(MotionDesk.longestHold) { [weak self] in
            self?.letGo()
            self?.pointer.mayHold = false
        }
    }

    private func letGo() {
        pointer.dwelling?.cancel()
        (pointer.dwelling, pointer.mayHold) = (nil, true)
        guard show.isHeld, !desk.isHeld else { return }
        show = show.letGo(at: wall, along: desk.voice)
        goOn()
    }

    // MARK: - Clicks

    /// Whether a click was meant for what was there a moment ago: the second one of two, or one on a play that has just ended.
    private var isTooSoon: Bool { wall - pointer.changedAt < MotionDesk.settling }

    /// The button went down. Returns whether it is for the strip, so that the card is not dragged along.
    public func press(at place: CGPoint) -> Bool {
        guard let button = strip.button(at: place) else { return false }
        guard !isTooSoon else { return true }
        switch button {
        case .play: toggle()
        case .speed: changeSpeed()
        case .track:
            pointer.isScrubbing = true
            seek(to: strip.part(at: place))
        }
        return true
    }

    /// The pointer went on with the button down.
    public func drag(to place: CGPoint) {
        if pointer.isScrubbing { seek(to: strip.part(at: place)) }
    }

    /// It stays where it was let go.
    public func release() { pointer.isScrubbing = false }

    /// A click on the paper ends what plays, and plays it again when nothing does. Without steps it does nothing, because fetching them
    /// is a question to Claude.
    public func click() {
        guard !isTooSoon, scene.reel.length > 0, desk.setting() != .never else { return }
        if !end() { play() }
    }

    func seek(to part: Double) {
        guard show.isOpen else { return }
        show = show.sought(to: part)
        goOn()
    }

    /// On or back by a part of it all, for VoiceOver.
    func move(_ part: Double) { seek(to: max(0, min(1, show.part(at: wall) + part))) }

    func changeSpeed() {
        show = show.going(show.speed.next, at: wall)
        goOn()
    }
}
