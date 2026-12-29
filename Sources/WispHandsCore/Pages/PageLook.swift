import CoreGraphics
import Foundation

/// What a page is asked for while a reflex runs: everything that can be seen in it, with its place. The same question each time, so a page cannot learn what is
/// looked for, and nothing that Claude writes goes into it.
public struct PageLook: Equatable, Sendable {
    /// The page that is meant. Another one that is in front by now does not answer.
    public let address: String
    static let limit = 60_000
    /// The script stops after this time, and says so.
    static let milliseconds = 60

    public init(address: String) { self.address = address }

    /// The script followed by its one argument.
    public func call(_ script: String) -> String {
        script + "({\"limit\":\(Self.limit),\"milliseconds\":\(Self.milliseconds),\"page\":\(PageQuestion.quoted(PageAddress.mark(of: address)))})"
    }
}

/// One thing in a page, in CSS pixels from the corner of the visible part.
public struct PageThing: Equatable, Sendable {
    public enum Kind: String, Sendable { case press, field, area, tile, text, frame }

    public let kind: Kind
    public let place: CGRect
    public let words: String
    public let isPressable: Bool, isDimmed: Bool
}

/// The answer to a `PageLook`. This is the only place that reads its lines. The page may have forged them, so whatever does not fit makes all of it void, and
/// places are cut to what can be seen.
public struct PageSight: Equatable, Sendable {
    private static let mostThings = 1_500, longestWords = 60
    /// From this part of the view on that is a canvas or a film, the page cannot say what is there. In percent.
    private static let drawn = 30.0

    public let size: CGSize
    public let things: [PageThing]
    /// Whether the page says what can be seen in it, and not a canvas, a film or a frame of another site.
    public let isTelling: Bool

    public init?(_ answer: String) {
        let lines = answer.split(separator: "\n", omittingEmptySubsequences: true)
        guard let head = lines.first?.split(separator: "\t", omittingEmptySubsequences: false).map(String.init), head.count == 13, head[0] == "eyes1",
              lines.count <= Self.mostThings + 1, let width = Self.number(head[1]), let height = Self.number(head[2]), width > 0, height > 0,
              let drawn = Self.number(head[10]) else { return nil }
        let view = CGRect(x: 0, y: 0, width: width, height: height)
        var things: [PageThing] = []
        for line in lines.dropFirst() {
            guard let thing = Self.thing(line) else { return nil }
            if let seen = thing.seen(in: view) { things.append(seen) }
        }
        let frames = things.filter { $0.kind == .frame }.reduce(0) { $0 + $1.place.width * $1.place.height } / (width * height) * 100
        let (isCut, isHidden) = (head[9] != "0", head[12] != "0")
        (size, self.things) = (view.size, things)
        isTelling = !isCut && !isHidden && drawn < Self.drawn && frames < Self.drawn
    }

    private static func thing(_ line: Substring) -> PageThing? {
        let parts = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 9, let kind = PageThing.Kind(rawValue: parts[0]), let x = number(parts[1]), let y = number(parts[2]),
              let width = number(parts[3]), let height = number(parts[4]), width >= 0, height >= 0 else { return nil }
        let words = String(PageSigns.visible(parts[8]).prefix(longestWords))
        return PageThing(kind: kind, place: CGRect(x: x, y: y, width: width, height: height), words: words, isPressable: parts[6].contains("p"), isDimmed: parts[6].contains("d"))
    }

    private static func number(_ text: String) -> Double? { Double(text).flatMap { $0.isFinite && abs($0) < 1e7 ? $0 : nil } }

    /// Where a thing is on the screen, if the visible part of the page is there. That needs to know nothing of zoom, toolbars and scrolling.
    public func place(of thing: PageThing, in view: CGRect) -> CGRect {
        let (across, down) = (view.width / size.width, view.height / size.height)
        return CGRect(x: view.minX + thing.place.minX * across, y: view.minY + thing.place.minY * down, width: thing.place.width * across, height: thing.place.height * down)
    }
}

private extension PageThing {
    func seen(in view: CGRect) -> PageThing? {
        let part = place.intersection(view)
        guard !part.isNull, part.width > 0, part.height > 0 else { return nil }
        return PageThing(kind: kind, place: part, words: words, isPressable: isPressable, isDimmed: isDimmed)
    }
}
