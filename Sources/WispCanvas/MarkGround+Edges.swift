import CoreGraphics

// Wisp's own: the frame of a button or a card, and where a tint ends that has none.

extension MarkGround {
    /// How far a side may be from where it was sent, and how much of it has to be there. Round corners are left out.
    private static let sideReach = 6, sideShare: CGFloat = 0.85, straightShare: CGFloat = 0.7
    /// Up to this height a line above and one below are enough. Something higher that has only these is a part of a page.
    private static let highestButton: CGFloat = 64
    /// As a part of the height that was sent.
    private static let leastFrame: CGFloat = 0.7
    /// How far above and below its words the edge of a button is.
    private static let buttonAir: ClosedRange<CGFloat> = 2 ... 18
    private static let longestButton: CGFloat = 420
    /// How far a tint without an edge of its own may give way to what can be read.
    private static let giving = 16, cardAir: CGFloat = 4
    /// Where even the best place has more edges than this for each point, there is a picture and no gap.
    private static let gapEdges: CGFloat = 0.12

    private struct Sides { let left, right, top, bottom: CGFloat? }

    /// Edges right beside the sides of `rect`, each as how far it is off.
    private func sides(of rect: CGRect) -> Sides {
        let (across, down) = (rect.width * Self.straightShare, rect.height * Self.straightShare)
        let steps = (0 ... Self.sideReach * 2).map { CGFloat($0 % 2 == 0 ? $0 / 2 : -($0 + 1) / 2) }
        func edge(_ length: CGFloat, _ strip: (CGFloat) -> CGRect) -> CGFloat? {
            texture.flatMap { texture in steps.first { texture.edges(in: strip($0)) >= length * Self.sideShare } }
        }
        return Sides(
            left: edge(down) { CGRect(x: rect.minX + $0, y: rect.midY - down / 2, width: 1, height: down) },
            right: edge(down) { CGRect(x: rect.maxX + $0 - 1, y: rect.midY - down / 2, width: 1, height: down) },
            top: edge(across) { CGRect(x: rect.midX - across / 2, y: rect.minY + $0, width: across, height: 1) },
            bottom: edge(across) { CGRect(x: rect.midX - across / 2, y: rect.maxY + $0 - 1, width: across, height: 1) }
        )
    }

    /// The button, field, bar or card that `rect` was sent for, right on its own edges. Nil if there are none.
    func frame(near rect: CGRect) -> CGRect? {
        let sides = sides(of: rect)
        guard let texture, let top = sides.top, let bottom = sides.bottom else { return nil }
        // An edge is counted at the point before it.
        let (y, end) = (rect.minY + top + 1, rect.maxY + bottom)
        // Two rows of a line of letters can be nearly full, too.
        guard end - y > rect.height * Self.leastFrame else { return nil }
        guard rect.height <= Self.highestButton else { return sides.left == nil && sides.right == nil ? nil : frame(rect, sides.left, sides.right, y, end) }
        // The side of a button is higher than any letter in it.
        let height = (end - y) * Self.straightShare, reach = -Self.sideReach ... Self.sideReach
        func side(_ x: (CGFloat) -> CGFloat) -> CGFloat? {
            reach.map { CGFloat($0) }.first { texture.edges(in: CGRect(x: x($0), y: (y + end - height) / 2, width: 1, height: height)) >= height * Self.sideShare }
        }
        let (left, right) = (side { rect.minX + $0 }, side { rect.maxX - $0 - 1 }.map { -$0 })
        // The lines between the rows of a table go on.
        return left != nil && right != nil || ends(at: [y - 1, end - 1], of: rect) ? frame(rect, left, right, y, end) : nil
    }

    private func frame(_ rect: CGRect, _ left: CGFloat?, _ right: CGFloat?, _ top: CGFloat, _ bottom: CGFloat) -> CGRect {
        let x = rect.minX + (left.map { $0 + 1 } ?? 0)
        return CGRect(x: x, y: top, width: rect.maxX + (right ?? 0) - x, height: bottom - top)
    }

    /// Whether edges at these heights are over soon beside `rect`.
    private func ends(at heights: [CGFloat], of rect: CGRect) -> Bool {
        let (near, far) = (CGFloat(Self.sideReach) + 1, CGFloat(10))
        return heights.allSatisfy { y in
            [rect.minX - near - far, rect.maxX + near].allSatisfy { (texture?.edges(in: CGRect(x: $0, y: y - 1, width: far, height: 3)) ?? 0) < far / 2 }
        }
    }

    /// The button that these words are in, if it is about as wide as what was sent.
    func button(around words: CGRect, sent rect: CGRect) -> CGRect? {
        guard let texture else { return nil }
        let middle = words.insetBy(dx: words.width * 0.1, dy: 0)
        func edge(_ row: (CGFloat) -> CGFloat) -> CGFloat? {
            stride(from: Self.buttonAir.lowerBound, through: Self.buttonAir.upperBound, by: 1).first {
                texture.edges(in: CGRect(x: middle.minX, y: row($0), width: middle.width, height: 1)) >= middle.width * Self.sideShare
            }
        }
        guard let up = edge({ words.minY - $0 }), let down = edge({ words.maxY + $0 - 1 }), abs(up - down) <= CGFloat(Self.sideReach) else { return nil }
        let (top, bottom) = (words.minY - up + 1, words.maxY + down)
        let (left, right) = (end(of: top, from: middle.minX, to: -1, bottom - top, texture), end(of: top, from: middle.maxX, to: 1, bottom - top, texture))
        let frame = CGRect(x: left, y: top, width: right - left, height: bottom - top)
        return rect.width > frame.width * 0.6 && frame.width < Self.longestButton ? frame : nil
    }

    /// Follows the upper edge of a button to one side, and then around its corner.
    private func end(of top: CGFloat, from start: CGFloat, to side: CGFloat, _ height: CGFloat, _ texture: ScreenTexture) -> CGFloat {
        let steps = stride(from: 0, through: Self.longestButton, by: 1)
        let straight = steps.first { texture.edges(in: CGRect(x: start + side * $0, y: top - 2, width: 1, height: 3)) < 1 } ?? Self.longestButton
        let corner = stride(from: -1, through: height / 2, by: 1).first {
            texture.edges(in: CGRect(x: start + side * (straight + $0), y: top + height * 0.3, width: 1, height: height * 0.4)) >= height * 0.4 * Self.sideShare
        }
        return start + side * (straight + (corner ?? height / 2))
    }

    // MARK: Tints

    /// A tint ends on the card's own edge if it has one near there. Otherwise it ends a little outside, between the lines and not in them.
    func card(around rect: CGRect) -> CGRect {
        let sides = sides(of: rect)
        let left = sides.left.map { $0 + 1 } ?? -Self.cardAir + gap(in: rect.height) { CGRect(x: rect.minX - Self.cardAir + $0 - 1, y: rect.minY, width: 3, height: rect.height) }
        let right = sides.right ?? Self.cardAir + gap(in: rect.height) { CGRect(x: rect.maxX + Self.cardAir + $0 - 2, y: rect.minY, width: 3, height: rect.height) }
        let top = sides.top.map { $0 + 1 } ?? -Self.cardAir + gap(in: rect.width) { CGRect(x: rect.minX, y: rect.minY - Self.cardAir + $0 - 1, width: rect.width, height: 3) }
        let bottom = sides.bottom ?? Self.cardAir + gap(in: rect.width) { CGRect(x: rect.minX, y: rect.maxY + Self.cardAir + $0 - 2, width: rect.width, height: 3) }
        return CGRect(x: rect.minX + left, y: rect.minY + top, width: rect.width + right - left, height: rect.height + bottom - top)
    }

    /// How far a side has to give way so that it runs through no letters.
    private func gap(in length: CGFloat, _ strip: (CGFloat) -> CGRect) -> CGFloat {
        guard let texture else { return 0 }
        let options = (-Self.giving ... Self.giving).map { step in (step: CGFloat(step), edges: texture.edges(in: strip(CGFloat(step)))) }
        let best = options.min { $0.edges + abs($0.step) < $1.edges + abs($1.step) }
        return best.flatMap { $0.edges < length * Self.gapEdges ? $0.step : nil } ?? 0
    }
}
