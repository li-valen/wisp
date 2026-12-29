import CoreGraphics
import Foundation
import WispCanvas
import WispCore
import WispHandsCore
import WispVisuals

/// The last answer as it was told, to tell it once more with everything that it showed on the screens. Of the page it has only the few words by which each mark is
/// found again, and never a picture.
struct ToldAnswer {
    typealias Kind = PenQueue.Job.Kind

    /// What a mark is found again by: something with a name near it, and where that was.
    struct Anchor: Equatable {
        let thing: MarkFinder.Thing
        /// On the desktop.
        let place: CGRect
        /// The mark goes around the thing itself, whichever size that has by then.
        var isAround = false
    }

    /// One thing that was marked or pointed at.
    struct Mark: Equatable {
        /// As it was drawn, in the pixels of its picture.
        let command: DrawCommand
        let picture: PixelSize
        let display: CGRect
        var note: ScreenNote?
        var isControl = false
        /// The best first. None if nothing there has a name.
        var anchors: [Anchor] = []
        /// The window that it stood on. Nil if nobody knows.
        var window: DeskWindow?
        /// How the companion drew it. Nil for a place that it pointed at.
        var job: PenJob?
    }

    /// Where the thing of a mark is now.
    enum Whereabouts: Equatable {
        case gone, unmoved
        case found(Anchor, at: CGRect)
    }

    enum Piece: Equatable {
        case words(String)
        case shown(Kind)
    }

    private(set) var pieces: [Piece] = []
    private var marks: [(kind: Kind, mark: Mark)] = []
    /// Whether they are those of a check of a proof, which stay while the person thinks.
    var marksStay = false
    /// It is a step that a guide has told by itself, so no answer in the conversation has these words.
    var isStep = false

    var words: String { pieces.reduce(into: "") { if case let .words(words) = $1 { $0 += words } } }
    /// Those that were seen, in their order.
    var shown: [Mark] { pieces.compactMap { if case let .shown(kind) = $0 { mark(of: kind) } else { nil } } }

    func mark(of kind: Kind) -> Mark? { marks.last { $0.kind == kind }?.mark }

    /// They come in pieces, wherever the text of the answer was cut.
    mutating func says(_ words: String) {
        if case let .words(before) = pieces.last { pieces = pieces.dropLast() + [.words(before + words)] } else { pieces += [.words(words)] }
    }
    mutating func shows(_ kind: Kind) { if kind != .wipe { pieces += [.shown(kind)] } }
    mutating func drew(_ kind: Kind, as mark: Mark) { marks = marks.filter { $0.kind != kind } + [(kind, mark)] }

    /// The marks of one layer that still wait are on another one now.
    mutating func moves(from old: UUID, to new: UUID) {
        func moved(_ kind: Kind) -> Kind { if case .mark(old, let index) = kind { .mark(new, index) } else { kind } }
        // Those that were drawn stay known by the old one, and none is on both.
        pieces = pieces.map { piece in if case let .shown(kind) = piece, mark(of: kind) == nil { .shown(moved(kind)) } else { piece } }
    }

    /// As much of it as belongs to these words, which can have been cut off. Nil if they are other words: then nobody knows what was shown with them.
    func upTo(_ reply: String) -> ToldAnswer? {
        let heard = Self.letters(reply).count
        guard heard > 0, Self.letters(words).starts(with: Self.letters(reply)) else { return nil }
        var (count, end) = (0, pieces.count)
        for (index, piece) in pieces.enumerated() {
            guard case let .words(words) = piece else { continue }
            count += words.letterCount
            guard count >= heard else { continue }
            // What was shown right after the last words belongs to these, if no others come.
            end = count > heard || Self.hasLetters(pieces[(index + 1)...]) ? index + 1 : pieces.count
            break
        }
        var next = self
        next.pieces = Array(pieces[..<end])
        return next
    }

    /// What was said with the thing at this place among the pieces: the first sentence after it, or the last one before if none comes.
    func sentence(with index: Int) -> String {
        func sentences(_ pieces: ArraySlice<Piece>) -> [String] {
            let (rest, parts) = SpeechChunker().appending(pieces.reduce(into: "") { if case let .words(words) = $1 { $0 += words } })
            // A long one is spoken in parts, which end with a comma.
            return (parts + rest.finish()).filter { $0.letterCount > 0 }.reduce(into: [String]()) { all, part in
                if let last = all.last, last.hasSuffix(",") { all = all.dropLast() + [last + " " + part] } else { all += [part] }
            }
        }
        return sentences(pieces[index...]).first ?? sentences(pieces[..<index]).last ?? ""
    }

    private static func hasLetters(_ pieces: ArraySlice<Piece>) -> Bool {
        pieces.contains { if case let .words(words) = $0 { words.letterCount > 0 } else { false } }
    }

    private static func letters(_ words: String) -> [Character] { words.filter { $0.isLetter || $0.isNumber } }
}

extension ToldAnswer.Mark {
    /// Whether it was only pointed at.
    var isPlace: Bool { if case .point = command { true } else { false } }

    /// Without any name, all that can be told is whether its window is still the same one at the same place.
    func isWhereItWas(among windows: [DeskWindow]?) -> Bool {
        guard let window, let windows else { return true }
        return windows.contains { $0.number == window.number && $0.isOnScreen && $0.frame == window.frame }
    }

    /// Whether it can be seen there. What it stands beside may still be in view when the thing itself was scrolled out of its window.
    func isInSight(at place: ToldAnswer.Whereabouts, among windows: [DeskWindow]?) -> Bool {
        guard case let .found(anchor, new) = place, let pixels = command.reach else { return place != .gone }
        let old = DrawnScreen(id: 1, displayFrame: display, picture: picture).onDesktop(pixels)
        let area = anchor.isAround ? new : old.offsetBy(dx: new.midX - anchor.place.midX, dy: new.midY - anchor.place.midY)
        let around = windows?.first { $0.number == window?.number && $0.isOnScreen }?.frame ?? display
        return around.intersection(display).insetBy(dx: -Self.overhang, dy: -Self.overhang).contains(area)
    }

    /// In points. A line around the edge of a window may stand out a little.
    private static let overhang: CGFloat = 6

    /// The same mark where its thing is now. Nil if that is gone.
    /// - Parameter screen: The same display with a new picture, which can have another size.
    func moved(to place: ToldAnswer.Whereabouts, on screen: DrawnScreen) -> DrawCommand? {
        switch place {
        case .gone: return nil
        case .unmoved: return onto(screen, by: .zero)
        case let .found(anchor, new):
            if anchor.isAround, let around = command.placed(around: screen.inPicture(new), on: screen.id) { return around }
            return onto(screen, by: CGVector(dx: new.midX - anchor.place.midX, dy: new.midY - anchor.place.midY))
        }
    }

    /// - Parameter shift: On the desktop.
    func onto(_ screen: DrawnScreen, by shift: CGVector) -> DrawCommand? {
        let old = DrawnScreen(id: screen.id, displayFrame: display, picture: picture)
        return command.mapped(onto: screen.id) { point in
            screen.inPicture(CGRect(origin: old.onDesktop(CGRect(origin: point, size: .zero)).origin, size: .zero).offsetBy(dx: shift.dx, dy: shift.dy)).origin
        }
    }
}

extension DrawCommand {
    /// The same kind of mark around something else. Nil for one that goes around nothing.
    func placed(around frame: CGRect, on screen: Int) -> DrawCommand? {
        switch self {
        case let .circle(_, label, _): .circle(around: frame, label: label, screen: screen)
        case let .box(_, label, _): .box(around: frame, label: label, screen: screen)
        case let .marker(_, label, _): .marker(over: frame, label: label, screen: screen)
        default: nil
        }
    }

    /// The same mark with every place of it moved, on that screen. Nil for a line on a board.
    func mapped(onto screen: Int, _ place: (CGPoint) -> CGPoint) -> DrawCommand? {
        func area(_ rect: CGRect) -> CGRect {
            let (start, end) = (place(rect.origin), place(CGPoint(x: rect.maxX, y: rect.maxY)))
            return CGRect(x: start.x, y: start.y, width: end.x - start.x, height: end.y - start.y)
        }
        switch self {
        case let .circle(around, label, _): return .circle(around: area(around), label: label, screen: screen)
        case let .box(around, label, _): return .box(around: area(around), label: label, screen: screen)
        case let .marker(over, label, _): return .marker(over: area(over), label: label, screen: screen)
        case let .point(at, label, _): return .point(at: place(at), label: label, screen: screen)
        case let .step(number, at, label, _): return .step(number: number, at: place(at), label: label, screen: screen)
        case let .arrow(from, to, label, _): return .arrow(from: place(from), to: place(to), label: label, screen: screen)
        case let .pen(places, label, _): return .pen(through: places.map(place), label: label, screen: screen)
        case let .underline(at, width, label, _):
            let line = area(CGRect(origin: at, size: CGSize(width: width, height: 0)))
            return .underline(at: line.origin, width: line.width, label: label, screen: screen)
        case .board, .node, .edge, .group, .bar, .dot, .axis, .col, .item, .focus, .clear: return nil
        }
    }

    /// All that it covers, in pixels. Nil for a line on a board.
    var reach: CGRect? {
        var places: [CGPoint] = []
        guard mapped(onto: 0, { places += [$0]; return $0 }) != nil, let first = places.first else { return nil }
        return places.reduce(CGRect(origin: first, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
    }
}
