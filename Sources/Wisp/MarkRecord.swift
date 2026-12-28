import CoreGraphics
import WispCanvas
import WispCore

/// What one answer showed on the screens, for the next question. No picture shows marks, and Claude's earlier answers come without their draw
/// lines. Without textures, which take some MB.
struct MarkRecord {
    /// Those with marks.
    private(set) var screens: [DrawnScreen] = []
    /// What the companion pointed at, each on a screen of its own.
    private(set) var points: [DrawnScreen] = []
    /// Whether the person took it away.
    var isWiped = false
    /// Nil while it is on the screen.
    var goneAt: ContinuousClock.Instant?

    /// With the marks that are on these screens now.
    func marking(_ screens: [DrawnScreen]) -> MarkRecord {
        var next = self
        next.screens = screens.filter(\.hasMarks).map { $0.with(texture: nil) }
        return next
    }

    func pointing(at command: DrawCommand, on screen: DrawnScreen) -> MarkRecord {
        var next = self
        next.points += [DrawnScreen(id: screen.id, displayFrame: screen.displayFrame, picture: screen.picture).adding(command)]
        return next
    }

    /// The mark that was made of the last point is kept now, and says all that there is to say about it.
    func keeping(_ screens: [DrawnScreen]) -> MarkRecord {
        var next = marking(screens)
        next.points = []
        return next
    }

    /// What was pointed at there is somewhere else by now.
    func losing(_ ground: [CGRect]) -> MarkRecord {
        var next = self
        next.points = points.filter { !$0.stands(on: ground) }
        return next
    }

    /// The draw lines, with their places in these pictures.
    static func lines(of screens: [DrawnScreen], on pictures: [CapturedScreen]) -> [String] {
        screens.flatMap { screen -> [String] in
            guard let index = pictures.firstIndex(where: { $0.displayFrame == screen.displayFrame }) else { return [] }
            let size = pictures[index].image.size
            let (across, down) = (CGFloat(size.width) / CGFloat(screen.picture.width), CGFloat(size.height) / CGFloat(screen.picture.height))
            return screen.told.compactMap { screen.line(of: $0, across: across, down: down, number: index + 1) }
        }
    }
}

extension DrawnScreen {
    /// Whether any of its marks is in one of these areas of the desktop.
    func stands(on ground: [CGRect]) -> Bool { middles.contains { middle in ground.contains { $0.contains(middle) } } }

    /// Those that the person has seen, also if they have made room for others since.
    var told: [Int] { left.subtracting(waiting).sorted() }

    /// The draw line of one of them, for a picture of another size.
    fileprivate func line(of index: Int, across: CGFloat, down: CGFloat, number: Int) -> String? {
        let line = marks[index].line(across: across, down: down, screen: number)
        guard let kind = notes[index]?.note.kind.rawValue else { return line }
        return line.map { "@" + kind + $0.drop { $0 != " " } }
    }
}
