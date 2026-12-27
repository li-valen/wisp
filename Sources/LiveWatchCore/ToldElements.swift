import CoreGraphics
import WispHandsCore

/// How a display looked when a list was read. Unlike a frame it may be kept.
struct ScreenGlance: Sendable {
    let display: LiveDisplay
    let serial: Int
    let gray: GrayImage

    init(_ frame: LiveFrame) {
        (display, serial, gray) = (frame.display, frame.serial, frame.gray)
    }
}

/// What Claude was told about the elements, and whether their numbers still mean that.
///
/// The reader checks that a number still has the same name. That is enough for a name nothing else has. For rows with the same
/// name, or none, the pictures are asked first, which costs nothing if the row has not moved. Only if they cannot tell, the
/// list is read again and the neighbours decide.
actor ToldElements {
    private struct Told {
        let list: ElementList
        let looks: [ScreenGlance]
    }

    private enum Sight {
        case there, elsewhere, unclear
    }

    /// The last list with each element.
    private var told: [ElementID: Told] = [:]
    /// Read since, without Claude knowing. The reader has taken its names for the right ones.
    private var unseen: ElementList?
    /// Counts what Claude was told, so that a second look that ends later does not count as newer.
    private var news = 0

    func forget() {
        told = [:]
        unseen = nil
        news += 1
    }

    func note(_ list: ElementList, looks: [ScreenGlance]) {
        // Pictures are large, so only the last ones are kept.
        let earlier = told.mapValues { Told(list: $0.list, looks: []) }
        let new = Told(list: list, looks: looks)
        told = earlier.merging(list.elements.map { ($0.id, new) }) { $1 }
        unseen = nil
        news += 1
    }

    /// Whether the number stands for something else than Claude was told, and the reader no longer notices.
    func wasRenamed(_ id: ElementID) -> Bool {
        guard let before = told[id]?.list.element(id), let now = unseen?.element(id) else { return false }
        return !ElementTrack.isLike(before, now)
    }

    /// Whether the element the reader has found at that place is the one Claude was told about. True if nothing speaks against
    /// it. Throws what `read` throws.
    func stillMeans(
        _ id: ElementID, at point: CGPoint, frames: any LiveFrames, read: @Sendable () async throws -> ElementList
    ) async throws -> Bool {
        guard let before = told[id], let thing = before.list.element(id), before.list.hasTwin(of: thing) else { return true }
        if sight(of: thing, before.looks, at: point, frames) == .there { return true }
        let known = news
        let list = try await read()
        if news == known { unseen = list }
        // The reader has just seen it. If it is not in the list, that was cut or the app was busy.
        guard let now = list.element(id) else { return true }
        guard ElementTrack.find(id, from: before.list, in: list) == .found(now) else { return false }
        let middle = CGPoint(x: now.frame.midX, y: now.frame.midY)
        return sight(of: thing, before.looks, at: middle, frames) != .elsewhere
    }

    /// Whether the pictures show the thing at that place now.
    private func sight(
        of thing: ScreenElement, _ looks: [ScreenGlance], at point: CGPoint, _ frames: any LiveFrames
    ) -> Sight {
        let middle = CGPoint(x: thing.frame.midX, y: thing.frame.midY)
        guard let look = looks.first(where: { $0.display.frame.contains(middle) }),
              let now = frames.newest(of: look.display.id), now.display == look.display,
              let area = look.display.pixels(of: thing.frame) else {
            // Without pictures, a row that has not moved is taken for the same.
            return abs(point.x - middle.x) < 1 && abs(point.y - middle.y) < 1 ? .there : .unclear
        }
        guard case let .found(right, down) = PatchFinder.find(area, of: look.gray, in: now.gray) else { return .unclear }
        let move = PatchMove(right: right, down: down)
        if look.display.place(of: move.applied(to: area)).contains(point) { return .there }
        // At the old place there may just be another one that looks the same.
        return move == .still ? .unclear : .elsewhere
    }
}

private extension ElementList {
    func element(_ id: ElementID) -> ScreenElement? {
        elements.first { $0.id == id }
    }

    func hasTwin(of thing: ScreenElement) -> Bool {
        thing.name.isEmpty || elements.contains { $0.id != thing.id && $0.kind == thing.kind && $0.name == thing.name }
    }
}
