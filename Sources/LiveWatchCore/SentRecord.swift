import CoreGraphics
import WispHandsCore

/// What Claude has of every screen in one task, and whose number is whose. A value: every change makes a new one, so a
/// picture that could not be made leaves no trace.
struct SentRecord: Sendable {
    struct Whole: Sendable {
        /// With the parts that came later filled in.
        let picture: SentPicture
        let partsSince: Int
    }

    /// The display each number belongs to, number 1 first. A number is never taken back.
    private var owners: [CGDirectDisplayID] = []
    /// The displays' own numbers. The others are parts and overviews.
    private var numbers: [CGDirectDisplayID: Int] = [:]
    private var wholes: [CGDirectDisplayID: Whole] = [:]
    private var parts: [Int: SentPicture] = [:]

    /// By number.
    var displays: [CGDirectDisplayID] {
        numbers.sorted { $0.value < $1.value }.map(\.key)
    }

    /// How many numbers are left that Claude may write.
    var numbersLeft: Int { max(LineLimits.screens.upperBound - owners.count, 0) }

    func number(of display: CGDirectDisplayID) -> Int? { numbers[display] }

    /// Also for the number of a part.
    func display(of number: Int) -> CGDirectDisplayID? {
        owners.indices.contains(number - 1) ? owners[number - 1] : nil
    }

    /// Nil when Claude has no picture of it, or only one from before it was moved or got another size.
    func whole(of display: LiveDisplay) -> Whole? {
        guard let number = numbers[display.id], let known = wholes[display.id],
              known.picture.screen == display.numbered(number) else { return nil }
        return known
    }

    func picture(number: Int) -> SentPicture? {
        if let part = parts[number] { return part }
        return display(of: number).flatMap { numbers[$0] == number ? wholes[$0]?.picture : nil }
    }

    // MARK: - What comes next

    /// Gives the ones that are new the next numbers.
    func numbering(_ displays: [CGDirectDisplayID]) -> SentRecord {
        displays.reduce(self) { record, display in
            guard record.numbers[display] == nil else { return record }
            var (next, number) = record.takingNumber(for: display)
            next.numbers[display] = number
            return next
        }
    }

    /// The next free number, for something that belongs to that display.
    func takingNumber(for display: CGDirectDisplayID) -> (record: SentRecord, number: Int) {
        var next = self
        next.owners.append(display)
        return (next, next.owners.count)
    }

    func addingWhole(of frame: LiveFrame) -> (record: SentRecord, screen: ScreenFrame) {
        let display = frame.display
        guard let number = numbers[display.id] else { return numbering([display.id]).addingWhole(of: frame) }
        let screen = display.numbered(number)
        var next = self
        if whole(of: display) == nil {
            // Its parts show places that are somewhere else now.
            next.parts = parts.filter { $0.value.display != display.id }
        }
        next.wholes[display.id] = Whole(
            picture: SentPicture(screen: screen, display: display.id, part: display.bounds, gray: frame.gray),
            partsSince: 0
        )
        return (next, screen)
    }

    /// The part gets the next free number. Nil when there is no whole picture that it could be a part of.
    func addingPart(_ area: PixelRect, of frame: LiveFrame) -> (record: SentRecord, screen: ScreenFrame)? {
        let id = frame.display.id
        guard let known = whole(of: frame.display), let gray = frame.gray.cropped(to: area),
              let filled = known.picture.gray.taking(area, from: frame.gray) else { return nil }
        var (next, number) = takingNumber(for: id)
        let screen = frame.display.numbered(number, showing: area)
        next.parts[number] = SentPicture(screen: screen, display: id, part: area, gray: gray)
        next.wholes[id] = Whole(
            picture: SentPicture(
                screen: known.picture.screen, display: id, part: known.picture.part, gray: filled
            ),
            partsSince: known.partsSince + 1
        )
        return (next, screen)
    }
}

private extension GrayImage {
    /// This picture with that area as it is in the other one. Nil unless both are of the same size and have the area.
    func taking(_ area: PixelRect, from other: GrayImage) -> GrayImage? {
        guard bounds == other.bounds, bounds.contains(area) else { return nil }
        var mixed = bytes
        for row in area.y..<area.maxY {
            let line = (row * width + area.x)..<(row * width + area.maxX)
            mixed[line] = other.bytes[line]
        }
        return GrayImage(width: width, height: height, bytes: mixed)
    }
}
