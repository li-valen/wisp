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

    /// A list that Claude may still get.
    private struct Kept {
        let told: Told
        let isNew: Bool
    }

    /// A head start looks when the keys go down, for a guess or two and at the release. Each has a picture of every display.
    private static let mostKept = 4

    private enum Sight {
        case there, elsewhere, unclear
    }

    /// The newest last.
    private var kept: [Kept] = []
    /// What Claude got last.
    private var last: ElementList?
    /// The last list with each element.
    private var told: [ElementID: Told] = [:]
    /// Read since, without Claude knowing. The reader has taken its names for the right ones.
    private var unseen: ElementList?
    /// Counts what Claude was told, so that a second look that ends later does not count as newer.
    private var news = 0

    func forget() {
        (told, last, kept, unseen) = ([:], nil, [], nil)
        news += 1
    }

    /// A list was read. Whether Claude gets it is not known yet.
    func keep(_ list: ElementList, looks: [ScreenGlance], isNew: Bool) {
        kept = (kept + [Kept(told: Told(list: list, looks: looks), isNew: isNew)]).suffix(Self.mostKept)
    }

    /// Claude gets this list. Without having been kept, it counts without pictures.
    func note(_ list: ElementList) {
        let known = kept.last { $0.told.list == list }
        let new = known?.told ?? Told(list: list, looks: [])
        // In a new task the numbers start again. Else the earlier ones stay, but without their pictures, which are large.
        let earlier = known?.isNew == true ? [:] : told.mapValues { Told(list: $0.list, looks: []) }
        told = earlier.merging(list.elements.map { ($0.id, new) }) { $1 }
        (last, kept, unseen) = (list, [], nil)
        news += 1
    }

    /// Whether the number stands for something else than Claude was told, and the reader no longer notices.
    func wasRenamed(_ id: ElementID) -> Bool {
        guard let before = told[id]?.list.element(id), let now = unseen?.element(id) else { return false }
        return !ElementTrack.isLike(before, now)
    }

    /// The control that Claude saw in the list at that place, if it says what it is. Not one whose words may change, as those
    /// of a text field do.
    func control(at point: CGPoint) -> ScreenElement? {
        let there = last?.elements.filter { $0.frame.contains(point) }.min { $0.frame.size.area < $1.frame.size.area }
        return there.flatMap { $0.kind.isNamedForGood && !$0.name.isEmpty ? $0 : nil }
    }

    /// Whether there is another control there now. No if it has no name. Numbers do not count, because many names count
    /// something or show a time.
    func isReplaced(at point: CGPoint, by now: ActionContext) -> Bool {
        guard let there = control(at: point), let kind = now.kind, !now.name.isEmpty else { return false }
        let words = { (name: String) in name.filter { !$0.isNumber } }
        return kind != there.kind || words(now.name) != words(there.name)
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

private extension CGSize {
    var area: Double { width * height }
}
