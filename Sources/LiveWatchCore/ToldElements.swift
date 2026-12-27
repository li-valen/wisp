import CoreGraphics
import WispHandsCore

/// A listing that can read without taking what it finds for what Claude knows. The hands' reader learns with every `read` which
/// name and which neighbour belong to a number, and would then no longer notice that a row was used for another one. MERGE.md
/// adds this to it.
public protocol ElementPeeking: Sendable {
    /// Like `ElementListing.read`, but the numbers go on meaning what they did.
    func peek() async throws -> ElementList
}

/// What Claude was told about the elements, and whether their numbers still mean that.
///
/// The reader checks that a number still has the same name. For a button with a name of its own that is enough. Rows and links
/// are used again for others, which may have the same name, so there the pictures are asked first. That costs next to nothing
/// where nothing has moved. Only if they cannot tell, the list is read again and the neighbours decide.
actor ToldElements {
    /// A list of its own that Claude does not get.
    struct SecondLook: Sendable {
        let list: ElementList
        /// Whether the reader takes this one for what Claude knows from now on.
        let isLearnt: Bool
    }

    private struct Told {
        let list: ElementList
        let looks: [ScreenGlance]
    }

    /// A list that Claude may still get.
    private struct Kept {
        let told: Told
        let isNew: Bool
    }

    private enum Sight {
        case there, elsewhere, unclear
    }

    /// A head start looks when the keys go down, for a guess or two and at the release. Each has a picture of every display.
    private static let mostKept = 4

    /// The newest last.
    private var kept: [Kept] = []
    /// What Claude got last.
    private var last: ElementList?
    /// The last list with each element.
    private var told: [ElementID: Told] = [:]
    /// What the reader has learnt since, without Claude knowing.
    private var learnt: [ElementID: ScreenElement] = [:]
    /// The one element that was compared with Claude's list when the reader learnt the last of it.
    private var proven: ElementID?
    /// Counts what Claude was told, so that a second look that ends later does not count as newer.
    private var news = 0

    func forget() {
        (told, last, kept, learnt, proven) = ([:], nil, [], [:], nil)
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
        (last, kept, learnt, proven) = (list, [], [:], nil)
        news += 1
    }

    /// The live view has begun. What Claude got last was read before that, together with pictures of the camera, and where the screens
    /// still look like those, these show it.
    func saw(_ looks: [ScreenGlance]) {
        guard let last else { return }
        let unseen = last.elements.map(\.id).filter { told[$0]?.looks.isEmpty ?? false }
        told = told.merging(unseen.map { ($0, Told(list: last, looks: looks)) }) { $1 }
    }

    /// Whether the number stands for something else than Claude was told, and the reader no longer notices.
    func wasRenamed(_ id: ElementID) -> Bool {
        guard let before = told[id]?.list.element(id), let now = learnt[id] else { return false }
        return !ElementTrack.isLike(before, now)
    }

    /// The control that Claude saw in the list at that place, if it says what it is. Not one whose words may change, as those
    /// of a text field do.
    func control(at point: CGPoint) -> ScreenElement? {
        let there = last?.elements.filter { $0.frame.contains(point) }.min { $0.frame.size.area < $1.frame.size.area }
        return there.flatMap { $0.kind.isNamedForGood && !$0.name.isEmpty ? $0 : nil }
    }

    /// Whether there is another control there now. No if it has no name.
    func isReplaced(at point: CGPoint, by now: ActionContext) -> Bool {
        guard let there = control(at: point), let kind = now.kind, !now.name.isEmpty else { return false }
        // The list leaves out what is inside a row and only says the same.
        let isInside = there.kind.isMadeOfParts && (kind.isMadeOfParts || kind == .field) && there.name.contains(now.name)
        return !isInside && (kind != there.kind || !ControlName.isSame(there.name, now.name, kind: kind))
    }

    /// Whether the element the reader has found at that place is the one Claude was told about. True if nothing speaks against
    /// it. Throws what `lookAgain` throws.
    func stillMeans(
        _ id: ElementID, at point: CGPoint, now frames: PresentFrames, lookAgain: @Sendable () async throws -> SecondLook
    ) async throws -> Bool {
        guard let before = told[id], let thing = before.list.element(id) else { return true }
        let hasTwin = before.list.hasTwin(of: thing)
        guard hasTwin || thing.kind.isOftenReused else { return true }
        let sight = try await sight(of: thing, before.looks, at: point, frames)
        if sight == .there { return true }
        // Which "Delete" it is, the reader knows by the text beside it, and it has learnt another one since.
        if hasTwin, !thing.kind.isMadeOfParts, learnt[id] != nil, proven != id { return false }
        let known = news
        let second = try await lookAgain()
        if second.isLearnt, news == known { learn(second.list) }
        // The reader has just found it. If it is not in the list all the same, that was cut or the app was busy.
        guard let now = second.list.element(id) else { return second.list.isCut && sight != .elsewhere }
        guard ElementTrack.find(id, from: before.list, in: second.list) == .found(now),
              try await self.sight(of: thing, before.looks, at: now.middle, frames) != .elsewhere else { return false }
        if news == known { proven = id }
        return true
    }

    /// Adds to what was learnt before: a list that was cut, or an app that was busy, unlearns nothing.
    private func learn(_ list: ElementList) {
        learnt = learnt.merging(list.elements.map { ($0.id, $0) }) { $1 }
        proven = nil
    }

    // MARK: - Pictures

    /// Whether the pictures show the thing at that place now. Unclear without a picture from then or from now.
    private func sight(
        of thing: ScreenElement, _ looks: [ScreenGlance], at point: CGPoint, _ frames: PresentFrames
    ) async throws -> Sight {
        guard let look = looks.first(where: { $0.display.frame.contains(thing.middle) }),
              let area = look.display.pixels(of: thing.frame), look.isSure(of: area),
              let now = try await frames.frame(of: look.display) else { return .unclear }
        let isAt = { (area: PixelRect) in look.display.place(of: area).contains(point) }
        // Nothing has changed around the old place. If the reader says that it is elsewhere, all of them look the same.
        if Self.isUnchanged(around: area, from: look.gray, to: now.gray) { return isAt(area) ? .there : .unclear }
        // Something has. So at the old place there may just be another one that looks the same.
        guard let place = PatchSearch(for: area, of: look.gray)?.find(in: now.gray), place.isSure,
              place.move != .still else { return .unclear }
        return isAt(place.move.applied(to: area)) ? .there : .elsewhere
    }

    /// Whether the thing and what is above and below it look exactly the same.
    private static func isUnchanged(around area: PixelRect, from old: GrayImage, to new: GrayImage) -> Bool {
        let rows = 64
        let near = PixelRect(x: area.x, y: area.y - rows, width: area.width, height: area.height + 2 * rows)
        guard let before = old.cropped(to: near), let now = new.cropped(to: near) else { return false }
        return PictureDiff().areas(from: before, to: now).isEmpty
    }
}

private extension ElementList {
    func element(_ id: ElementID) -> ScreenElement? {
        elements.first { $0.id == id }
    }

    func hasTwin(of thing: ScreenElement) -> Bool {
        thing.name.isEmpty || elements.contains { $0.id != thing.id && ElementTrack.isSame($0, thing) }
    }
}

private extension ScreenElement {
    var middle: CGPoint { CGPoint(x: frame.midX, y: frame.midY) }
}

private extension ElementKind {
    /// Those of which there are many, so that the app uses one for another when the list moves.
    var isOftenReused: Bool { [.row, .cell, .link, .item].contains(self) }
    /// These are called by what stands in them.
    var isMadeOfParts: Bool { [.row, .cell].contains(self) }
}

private extension CGSize {
    var area: Double { width * height }
}
