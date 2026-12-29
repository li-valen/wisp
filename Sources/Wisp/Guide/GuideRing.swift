import CoreGraphics
import WispCore
import WispHandsCore

/// Keeps the ring of a step on its thing. A mark never slides along: it goes when something under it moves, and is drawn once more where the thing is as soon
/// as that rests. While the thing is out of view there is no ring, and it comes back with the thing.
@MainActor
final class GuideRing {
    /// How long a page has to stand still after it was scrolled.
    static let quiet: Duration = .milliseconds(200)
    /// How far beside something a hand can take hold of it.
    private static let reach: CGFloat = 24
    /// A control that is off by less has not moved.
    private static let tolerance: CGFloat = 4

    /// What it is on.
    private struct Thing {
        var mark: Drawings.GuideMark
        let control: NamedControl?
        /// Where that was then. The ring may only be around a part of it.
        var spot: CGRect?
        /// The window as it was when the ring was drawn there. Nil on the menu bar.
        var window: DeskWindow?
    }

    /// Called with the place of a ring that was drawn anew.
    var onDraw: (CGRect) -> Void = { _ in }
    private let drawings: Drawings
    private let find: (MarkFinder.Thing, CGRect) async -> CGRect?
    private let mainHeight: @MainActor () -> CGFloat
    private var thing: Thing?
    /// What was dragged away, where it probably is.
    private var taken: Drawings.GuideMark?
    /// The windows at the look before.
    private var before: [DeskWindow] = []
    private var finding: Task<Void, Never>?
    /// Its place is not known any more, or nothing is there.
    private var isLost = false

    var mark: Drawings.GuideMark? { thing?.mark }
    /// One that waits for its words is not gone.
    private var isGone: Bool { drawings.guideMark == nil && drawings.comingGuideMark == nil }

    init(_ drawings: Drawings, mainHeight: @escaping @MainActor () -> CGFloat = { TaskCamera.mainHeight }, find: @escaping (MarkFinder.Thing, CGRect) async -> CGRect?) {
        (self.drawings, self.mainHeight, self.find) = (drawings, mainHeight, find)
    }

    /// - Parameter element: The control that it is on, if the list has one there.
    func begin(_ mark: Drawings.GuideMark, on element: ScreenElement?) {
        finding?.cancel()
        (isLost, taken) = (false, nil)
        let middle = CGPoint(x: mark.place.midX, y: mark.place.midY), windows = drawings.keeper.latest
        thing = Thing(
            mark: mark, control: element.flatMap(NamedControl.init), spot: element.map(place), window: windows.first { $0.isOnScreen && $0.frame.contains(middle) }
        )
        drawings.watchers.insert(.guide)
    }

    func end() {
        finding?.cancel()
        (thing, taken, before) = (nil, nil, [])
        drawings.watchers.remove(.guide)
        drawings.keeper.guidesWindow = nil
    }

    // MARK: - What moves

    /// Something was scrolled. Whether it was the page with the ring, `MarkKeeper` has found out already.
    func scrolled() {
        guard thing != nil, isGone else { return }
        isLost = true
        look(after: Self.quiet)
    }

    /// What was marked was dragged away, so the ring goes. Nobody can say for sure where that is now, unless it is a control.
    /// - Returns: Where it probably is. They may drag it further from there.
    func dragged(from start: CGPoint, to end: CGPoint) -> Drawings.GuideMark? {
        let marked = thing.flatMap { $0.control == nil && $0.mark.place.contains(start) ? $0.mark : nil }
        let mark = marked ?? taken.flatMap { $0.place.insetBy(dx: -Self.reach, dy: -Self.reach).contains(start) ? $0 : nil }
        guard let mark, !mark.place.contains(end) else { return nil }
        if thing != nil { drawings.dropGuideMark() }
        finding?.cancel()
        thing = nil
        let place = mark.place.offsetBy(dx: end.x - start.x, dy: end.y - start.y)
        taken = Drawings.GuideMark(place: place, label: mark.label, display: mark.display)
        return taken
    }

    /// Where all windows are, twice a second.
    func looked(at windows: [DeskWindow]) {
        defer { before = windows }
        if let mark = drawings.guideMark, thing?.window == nil {  // nobody had looked when it was drawn
            thing?.window = windows.first { $0.isOnScreen && $0.frame.contains(CGPoint(x: mark.place.midX, y: mark.place.midY)) }
        }
        guard let thing, isGone, let old = thing.window, let new = windows.first(where: { $0.number == old.number }), new.isOnScreen else { return }
        if new.frame != old.frame { isLost = true }
        // Still on its way, or something else is in front of it and would be looked at.
        guard new.frame != old.frame, before.contains(new), windows.first(where: \.isOnScreen)?.number == new.number else { return }
        self.thing?.window = new
        guard new.frame.size == old.frame.size else { return look() }
        draw(at: thing.mark.place.offsetBy(dx: new.frame.minX - old.frame.minX, dy: new.frame.minY - old.frame.minY))
    }

    /// A list was read for another reason. It costs nothing to see whether the ring is still right.
    func seen(in list: ElementList) {
        guard let thing, let control = thing.control, isSameWindow(list.app) else { return }
        guard let found = control.find(in: list) else {
            // One of the same name may have come beside it, and then this one is still right.
            let isThere = list.elements.contains { near(place(of: $0), thing.spot) }
            if !isThere, !list.isCut {
                isLost = true
                if !isGone { drawings.dropGuideMark() }
            }
            return
        }
        let place = place(of: found)
        if isGone || !near(place, thing.spot) { draw(at: place) }
    }

    /// Once more, if it is not there and nothing has moved: an answer was cut off before it was drawn.
    func restore() { if let thing, isGone, !isLost { draw(at: thing.mark.place) } }

    // MARK: - Drawing it anew

    private func look(after quiet: Duration = .zero) {
        finding?.cancel()
        guard let thing else { return }
        finding = Task { [weak self, find] in
            do { try await Task.sleep(for: quiet) } catch { return }
            // The words on a button may stand in the text as well.
            let wanted = MarkFinder.Thing(control: thing.control, words: thing.control == nil ? thing.mark.label : "")
            guard let place = await find(wanted, thing.mark.display), !Task.isCancelled, let self, isGone else { return }
            draw(at: place)
        }
    }

    private func draw(at place: CGRect) {
        guard var mark = thing?.mark else { return }
        guard let display = drawings.displays().map(\.frame).first(where: { $0.contains(CGPoint(x: place.midX, y: place.midY)) }) else { return }
        mark = Drawings.GuideMark(place: place, label: mark.label, display: display, isControl: mark.isControl)
        thing?.mark = mark
        thing?.spot = place
        isLost = false
        drawings.drawGuideMark(mark)
        onDraw(place)
    }

    private func isSameWindow(_ app: WispHandsCore.FrontApp?) -> Bool {
        guard let window = thing?.window, let number = app?.windowNumber else { return true }
        return UInt32(number) == window.number
    }

    private func place(of element: ScreenElement) -> CGRect { QuartzSpace.flipped(element.frame, mainHeight: mainHeight()) }

    private func near(_ one: CGRect, _ other: CGRect?) -> Bool {
        guard let other else { return false }
        return abs(one.midX - other.midX) <= Self.tolerance && abs(one.midY - other.midY) <= Self.tolerance
    }
}
