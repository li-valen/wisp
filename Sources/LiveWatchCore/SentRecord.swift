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

    /// The display each number belongs to, number 1 first. Also of pictures that Claude may never get.
    private var owners: [CGDirectDisplayID] = []
    /// The highest number that Claude has seen. One up to here is never given to anything else.
    private var lastSent = 0
    /// The displays' own numbers. The others are parts and overviews.
    private var numbers: [CGDirectDisplayID: Int] = [:]
    private var wholes: [CGDirectDisplayID: Whole] = [:]
    private var parts: [Int: SentPicture] = [:]
    /// Displays that were gone when somebody asked for them, so that others were shown under their numbers.
    private var lent: Set<CGDirectDisplayID> = []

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

    /// Whether its number still means other displays to the hands, although it may be back.
    func isLent(_ display: CGDirectDisplayID) -> Bool { lent.contains(display) }

    /// Nil when Claude has no picture of it, or only one from before it was moved or got another size.
    func whole(of display: LiveDisplay) -> Whole? {
        guard let number = numbers[display.id], let known = wholes[display.id],
              known.picture.screen == display.numbered(number) else { return nil }
        return known
    }

    /// The numbers of what is known, whole screens and parts.
    var known: Set<Int> { Set(parts.keys).union(wholes.keys.compactMap { numbers[$0] }) }

    func picture(number: Int) -> SentPicture? {
        if let part = parts[number] { return part }
        return display(of: number).flatMap { numbers[$0] == number ? wholes[$0]?.picture : nil }
    }

    var origins: [Int: PartOrigin] {
        parts.compactMapValues { part in
            numbers[part.display].map { PartOrigin(screen: $0, x: part.part.x, y: part.part.y) }
        }
    }

    // MARK: - Numbers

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

    func lending(_ display: CGDirectDisplayID) -> SentRecord {
        var next = self
        next.lent.insert(display)
        return next
    }

    // MARK: - What Claude gets

    /// Claude has something else under these numbers now, and what that is nobody here knows.
    func forgetting(_ numbers: [Int]) -> SentRecord {
        numbers.reduce(into: self) { record, number in
            record.parts[number] = nil
            if let display = display(of: number), self.numbers[display] == number { record.wholes[display] = nil }
        }
    }

    /// Claude has these now, whole pictures and parts. `numbers` are those of everything it got. The ones that were taken for
    /// something it did not get are free again.
    func having(_ pictures: [SentPicture], numbers sent: [Int]) -> SentRecord {
        var next = pictures.reduce(self) { $0.adding($1) }
        next.lent.subtract(pictures.map(\.display))
        next.lastSent = max(lastSent, sent.max() ?? 0)
        next.owners = Array(owners.prefix(max(next.lastSent, numbers.values.max() ?? 0)))
        return next
    }

    private func adding(_ picture: SentPicture) -> SentRecord {
        let (id, number) = (picture.display, picture.screen.number)
        var next = self
        if numbers[id] == number {
            // After a move or with another size, its parts show places that are somewhere else now.
            if wholes[id]?.picture.screen != picture.screen { next.parts = parts.filter { $0.value.display != id } }
            next.wholes[id] = Whole(picture: picture, partsSince: 0)
        } else if let known = wholes[id], let filled = known.picture.gray.filling(picture.part, with: picture.gray) {
            next.parts[number] = picture
            next.wholes[id] = Whole(
                picture: SentPicture(screen: known.picture.screen, display: id, part: known.picture.part, gray: filled),
                partsSince: known.partsSince + 1
            )
        }
        return next
    }
}

private extension GrayImage {
    /// This picture with that area as in the other one, which shows nothing else. Nil unless the sizes fit.
    func filling(_ area: PixelRect, with other: GrayImage) -> GrayImage? {
        guard bounds.contains(area), other.width == area.width, other.height == area.height else { return nil }
        var mixed = bytes
        for row in 0..<area.height {
            let start = (area.y + row) * width + area.x
            let line = (row * area.width)..<((row + 1) * area.width)
            mixed.replaceSubrange(start..<(start + area.width), with: other.bytes[line])
        }
        return GrayImage(width: width, height: height, bytes: mixed)
    }
}
