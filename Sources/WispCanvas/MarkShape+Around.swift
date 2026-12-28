import CoreGraphics

// What goes around something: a loop for a few words, a circle for a small button, a tint for a picture or a card. Never a frame around a text.

extension MarkShape {
    private enum Size {
        /// A button or an icon is at most this large.
        static let button: CGFloat = 54
        /// A row of buttons.
        static let row: CGFloat = 64
        static let longest: CGFloat = 640
        /// Something in a picture that Claude wants to have circled, such as a face or the bar in a chart that sticks out.
        static let thing: CGFloat = 170, longestThing: CGFloat = 420
        /// A few short lines that stand alone, such as a name and its number.
        static let block = CGSize(width: 230, height: 100)
        /// What such a block needs on each side. In a card its edge is near.
        static let blockSide: CGFloat = 5
        /// From this height on, letters are those of a heading.
        static let heading: CGFloat = 21
    }

    private static let marginGap: CGFloat = 10
    /// Words are wider than high. An icon is not, nor is a single digit.
    private static let wordShape: CGFloat = 1.15
    /// How much higher than its words a button is.
    private static let buttonShape: CGFloat = 1.7
    /// As a part of its height. A longer line of small letters has a line under it.
    private static let flattest: CGFloat = 20
    /// The loop starts a little inside of its own end, as a hand draws it.
    private static let loopStart: CGFloat = -2.3, loopSweep: CGFloat = 2 * .pi + 0.6
    private static let loopSpread: ClosedRange<CGFloat> = -1.5 ... 4
    /// The room that a loop has at least between its middle and its words, and as a part of what there is up to the next ones.
    private static let leastAir: CGFloat = 2.5, airPart: CGFloat = 0.5
    /// The air around something high and narrow, which needs no more on its long sides.
    private static let slimAir: CGFloat = 11

    /// - Parameters:
    ///   - isFrame: It was sent as an area.
    ///   - isControl: `rect` is the frame of a button or a row, as the app that shows it says.
    static func around(_ rect: CGRect, isFrame: Bool, isControl: Bool, _ index: Int, _ label: String, _ ground: MarkGround) -> MarkShape? {
        // A round button with a sign in it is no text on several lines.
        let isBlob = rect.width < rect.height * wordShape && rect.height <= Size.block.height
        let text = ground.text(in: rect), isLink = isControl && text.count == 1 && text[0].isCrowded && rect.height < text[0].frame.height * 1.6
        if isControl, !isLink { return thing(rect, isFrame: isFrame, index, label, ground) }
        if let button = ground.frame(near: rect) ?? button(around: text, sent: rect, ground) { return thing(button, isFrame: isFrame, index, label, ground) }
        if let first = text.first, text.count == 1 ? first.frame.width > first.frame.height * wordShape : !isBlob {
            if let mark = around(text, index, label, ground) { return mark }
        }
        switch ground.paragraph(in: rect) {
        case _ where isBlob: return thing(rect, isFrame: isFrame, index, label, ground)
        case let .short(lines): return highlight(over: lines, index, label, ground)
        case let .long(text): return margin(text, index, label, ground)
        case .none where !isFrame && (2 ... 3).contains(text.count): return highlight(over: rect, index, label, ground)
        case .none: return thing(rect, isFrame: isFrame, index, label, ground)
        }
    }

    /// Words that have a lot of room above and below in a place that is as high as a button are probably in one, even if its edge is too faint to be found.
    private static func button(around text: [FoundWords], sent rect: CGRect, _ ground: MarkGround) -> CGRect? {
        guard let words = text.first, text.count == 1 else { return nil }
        if let button = ground.button(around: words.frame, sent: rect) { return button }
        let isAiry = rect.height > words.frame.height * buttonShape && rect.height <= Size.row && rect.insetBy(dx: 2, dy: 2).contains(words.frame)
        return isAiry && !words.isCrowded && words.frame.width + Size.row * 1.5 > rect.width ? rect : nil
    }

    /// Around lines of text that stand there by themselves. Nil if they are a text to read.
    private static func around(_ text: [FoundWords], _ index: Int, _ label: String, _ ground: MarkGround) -> MarkShape? {
        let all = text.reduce(CGRect.null) { $0.union($1.frame) }
        if text.count == 1, let words = text.first {
            // A loop would touch the words beside it, and around a whole line it would look like a frame.
            if words.isCrowded { return highlight(over: words.frame.insetBy(dx: 1, dy: 0), index, label, ground) }
            return all.width > min(Size.longest, all.height * flattest) ? underlines(text.map(\.frame), index, label, ground) : loop(around: words, index, label)
        }
        if text.allSatisfy({ $0.frame.height >= Size.heading }) {
            return text.count <= 3 ? underlines(text.map(\.frame), index, label, ground) : margin(all, index, label, ground)
        }
        guard all.height <= Size.block.height, all.width <= Size.block.width, let above = text.first?.above, let below = text.last?.below else { return nil }
        let block = FoundWords(frame: all, left: text.map(\.left).min() ?? 0, right: text.map(\.right).min() ?? 0, above: above, below: below)
        return block.isCrowded(within: Size.blockSide) ? nil : loop(around: block, index, label)
    }

    /// Something that is no text: a button, an icon, a bar, a picture, a chart or a card.
    private static func thing(_ rect: CGRect, isFrame: Bool, _ index: Int, _ label: String, _ ground: MarkGround) -> MarkShape {
        let (short, long) = (min(rect.width, rect.height), max(rect.width, rect.height))
        if long <= Size.button { return ring(rect, index, label, ground) }
        if rect.height <= Size.row, rect.width <= Size.longest { return loop(around: rect, index, label, ground) }
        return !isFrame && short <= Size.thing && long <= Size.longestThing ? loop(around: rect, index, label, ground) : area(rect, index, label, ground)
    }

    // MARK: Words

    /// A see-through stroke over light letters on red or orange would make them gray, so these get a line under them.
    static func highlight(over rect: CGRect, _ index: Int, _ label: String, _ ground: MarkGround) -> MarkShape? {
        let bands = ground.bands(over: rect)
        guard !bands.isEmpty else { return nil }
        let isLost = bands.contains { MarkTint.wash(on: ground.texture?.colors(in: $0) ?? [], strength: 1) == nil }
        return isLost ? underlines(bands.map { $0.insetBy(dx: 0, dy: 1) }, index, label, ground) : marker(bands, index, label)
    }

    /// One line under each line of words, one after the other.
    private static func underlines(_ lines: [CGRect], _ index: Int, _ label: String, _ ground: MarkGround) -> MarkShape {
        let marks = lines.map { frame -> MarkShape in
            let at = ground.underline(CGPoint(x: frame.minX, y: frame.maxY - 2), width: frame.width, height: frame.height)
            return underline(at, frame.width, index, label, height: at.y - frame.minY)
        }
        return MarkShape(
            .line, index, label, routes: marks.flatMap(\.routes), anchor: marks.reduce(CGRect.null) { $0.union($1.anchor) }, zones: marks.flatMap(\.zones)
        )
    }

    private static func ring(_ rect: CGRect, _ index: Int, _ label: String, _ ground: MarkGround) -> MarkShape {
        let less = ground.ringTightness(rect, across: 9, down: 9)
        let long = max(rect.width, rect.height) / 2 + 9 - less
        // Nearly a circle, also around a button that is wider than high.
        let (a, b) = (max(rect.width / 2 + 9 - less, long * 0.84), max(rect.height / 2 + 9 - less, long * 0.84))
        let outer = CGRect(center: rect.center, size: CGSize(width: a * 2 + 5, height: b * 2 + 5))
        return MarkShape(.ring, index, label, routes: [round(rect.center, a, b)], anchor: outer, zones: [outer])
    }

    /// How far a loop is from what it goes around, where there is room.
    private static func air(around rect: CGRect) -> CGSize {
        rect.height > rect.width * 2 ? CGSize(width: slimAir, height: slimAir) : CGSize(width: 12 + min(rect.width * 0.03, 8), height: 8 + min(rect.height * 0.06, 5))
    }

    /// Between its words and the ones beside them, on each side as far away as there is room.
    private static func loop(around words: FoundWords, _ index: Int, _ label: String) -> MarkShape {
        let air = air(around: words.frame)
        func share(_ usual: CGFloat, _ room: CGFloat) -> CGFloat { min(usual, max(leastAir, room * airPart)) }
        let (left, right) = (share(air.width, words.left), share(air.width, words.right))
        let (top, bottom) = (share(air.height, words.above), share(air.height, words.below))
        let isTight = min(left, right) < air.width / 2 || min(top, bottom) < air.height / 2
        let spread = (isTight ? 0 : loopSpread.lowerBound) ... min(loopSpread.upperBound, max(0.5, min(words.above - top, words.below - bottom) - 2))
        // Letters hardly ever reach into their corners.
        let inner = words.frame.insetBy(dx: words.frame.width * 0.015, dy: words.frame.height * 0.07)
        let outer = CGRect(x: words.frame.minX - left, y: words.frame.minY - top, width: words.frame.width + left + right, height: words.frame.height + top + bottom)
        return loop(outer, around: inner, spread: spread, index, label)
    }

    /// Around something that has corners, as a button does.
    private static func loop(around rect: CGRect, _ index: Int, _ label: String, _ ground: MarkGround) -> MarkShape {
        let air = air(around: rect), less = ground.ringTightness(rect, across: air.width, down: air.height)
        let inner = rect.insetBy(dx: rect.width * -0.005, dy: rect.height * -0.025)
        return loop(rect.insetBy(dx: less - air.width, dy: less - air.height), around: inner, spread: less > 2 ? 0 ... 2 : loopSpread, index, label)
    }

    /// Goes around once and a bit, a touch askew, and its end runs clear of its start.
    private static func loop(_ outer: CGRect, around inner: CGRect, spread: ClosedRange<CGFloat>, _ index: Int, _ label: String) -> MarkShape {
        let (a, b, center) = (outer.width / 2, outer.height / 2, outer.center)
        let (x, y) = (max(center.x - inner.minX, inner.maxX - center.x) / a, max(center.y - inner.minY, inner.maxY - center.y) / b)
        let power = stride(from: 2.0, through: 7, by: 0.2).first { pow(x, $0) + pow(y, $0) <= 1 } ?? 7
        let tilt = -min(0.03, 2.5 / max(a, b))
        let route = (0 ... 96).map { step -> CGPoint in
            let part = CGFloat(step) / 96, angle = loopStart + loopSweep * part
            // Only its end leaves the loop. Its sides stay where there is room for them.
            let out = spread.lowerBound + (spread.upperBound - spread.lowerBound) * pow(part, 3)
            let (dx, dy) = (sided(cos(angle), power) * (a + out), sided(sin(angle), power) * (b + out))
            return CGPoint(x: center.x + dx - dy * tilt, y: center.y + dy + dx * tilt)
        }
        let frame = outer.insetBy(dx: -spread.upperBound, dy: -spread.upperBound)
        return MarkShape(.loop, index, label, routes: [route], anchor: frame, zones: [frame])
    }

    private static func sided(_ value: CGFloat, _ power: CGFloat) -> CGFloat { (value < 0 ? -1 : 1) * pow(abs(value), 2 / power) }

    private static func area(_ rect: CGRect, _ index: Int, _ label: String, _ ground: MarkGround) -> MarkShape {
        let inside = ground.bounds.insetBy(dx: 2, dy: 2)
        let area = ground.card(around: rect).intersection(inside)
        let frame = area.isNull ? rect : area
        let route = (0 ... 32).map { step -> CGPoint in
            let open = frame.opened(by: CGFloat(step) / 32)
            return CGPoint(x: open.maxX, y: open.maxY)
        }
        return MarkShape(.area, index, label, routes: [route], anchor: frame, zones: [frame])
    }

    /// `text` is where the lines of the paragraph are.
    private static func margin(_ text: CGRect, _ index: Int, _ label: String, _ ground: MarkGround) -> MarkShape {
        let isLeft = text.minX - marginGap > ground.bounds.minX + 4
        let x = isLeft ? text.minX - marginGap : text.maxX + marginGap
        let route = (0 ... 16).map { step -> CGPoint in
            let part = CGFloat(step) / 16
            return CGPoint(x: x - sin(part * .pi) * 1.6, y: text.minY - 1 + (text.height + 2) * part)
        }
        let whole = text.union(CGRect(x: x - 3, y: text.minY, width: 6, height: text.height))
        return MarkShape(.margin, index, label, routes: [route], anchor: whole, zones: [whole])
    }
}
