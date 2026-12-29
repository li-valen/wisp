import CoreGraphics
import Foundation
import WispCanvas
import WispCore

/// The one ring of a guide. An answer draws it like any other mark, and once that is over it stays until its step is done, however long that takes. It goes out
/// of sight and comes back with its window, like marks that somebody has kept.
extension Drawings {
    struct GuideMark: Equatable {
        /// What it goes around, on the desktop in AppKit global coordinates.
        let place: CGRect
        let label: String
        /// The display that it is on.
        let display: CGRect
        /// Whether it is right on a control that the list of the front window knows.
        var isControl = false
    }

    /// The ring that can be seen now, or is out of sight with its window. Nil before the pen has begun it.
    var guideMark: GuideMark? { ((answer.isStep ? stepScreen(\.seen) : nil) ?? keeper.guides?.screen).flatMap(Self.mark(on:)) }
    /// The ring of the step that this answer shows, also while it still waits for its words.
    var comingGuideMark: GuideMark? { answer.isStep ? stepScreen(\.left).flatMap(Self.mark(on:)) : nil }

    /// The first thing that this answer has marked. A step has one ring, so whatever else it has drawn is not it.
    private func stepScreen(_ places: (DrawnScreen) -> Set<Int>) -> DrawnScreen? {
        guard let screen = screens.first(where: { !places($0).isEmpty }), let first = places(screen).min() else { return nil }
        return screen.erasing(screen.left.subtracting([first]))
    }

    private static func mark(on screen: DrawnScreen) -> GuideMark? {
        guard let index = screen.left.min(), let area = screen.area(of: screen.marks[index]) else { return nil }
        let place = area.insetBy(dx: DrawnScreen.labelRoom, dy: DrawnScreen.labelRoom)
        return GuideMark(place: place, label: screen.marks[index].shown?.0 ?? "", display: screen.displayFrame, isControl: screen.controls.contains(index))
    }

    /// The answer that showed a step is over, or was stopped. Nothing moves: the ring only belongs to the guide from now on.
    func keepGuideMark() {
        guard answer.isStep, let screen = stepScreen(\.seen) else { return }
        keeper.keepForGuide(screen)
        screens = screens.map { $0.cleared() }
    }

    /// The ring goes at once.
    /// - Parameter isDone: Its step is done, so a tick stands there for a moment.
    func dropGuideMark(isDone: Bool = false) {
        guard let mark = guideMark ?? comingGuideMark else { return }
        if isDone { tick = GuideTick(beside: mark) }
        keeper.dropGuides()
        if answer.isStep, screens.hasMarks { screens = screens.map { $0.cleared() } }
    }

    /// Draws it once more, after its window has moved or was scrolled. No answer is about it, and the companion stays where it is.
    func drawGuideMark(_ mark: GuideMark, isFixed: Bool = false) {
        let size = PixelSize(width: Int(mark.display.width), height: Int(mark.display.height))
        let empty = DrawnScreen(id: 1, displayFrame: mark.display, picture: size)
        let command = DrawCommand.circle(around: empty.inPicture(mark.place), label: mark.label, screen: empty.id)
        let coming = empty.adding(command, isFixed: isFixed, isControl: mark.isControl, cue: MarkCue(sentence: 0, stays: true))
        guard let staging = coming.staging(of: 0) else { return }
        keeper.dropGuides()
        keeper.keepForGuide(coming.cued(0, with: 0, pen: InkSpan(start: now(), length: staging.pen.within(Self.redrawing).length)), standsAnew: true)
    }

    private static let redrawing: TimeInterval = 0.42
}

extension MarkKeeper {
    var guides: KeptMarks? { kept.first(where: \.isGuides) }

    /// - Parameter standsAnew: It was drawn on the windows as they are now, and not as they were in the last pictures.
    func keepForGuide(_ screen: DrawnScreen, standsAnew: Bool = false) {
        let marks = KeptMarks(screen: screen, batch: UUID(), hiddenSince: hidden.contains(screen.layer) ? now() : nil, isGuides: true)
        kept = kept.filter { !$0.isGuides } + [marks]
        if standsAnew { stand([], on: latest) } else if let pictured { stand([], on: pictured) }
        guidesWindow = footings[screen.layer]?.windows.first?.number ?? guidesWindow
    }

    func dropGuides() { if guides != nil { kept = kept.filter { !$0.isGuides } } }
}
