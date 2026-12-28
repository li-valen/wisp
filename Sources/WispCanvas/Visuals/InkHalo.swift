import CoreGraphics
import Foundation

/// The bare paper around letters, so that a line behind them ends a little before each of them. As a shape, made once: drawing the letters many
/// times over in every frame would cost more than the whole picture.
public extension InkWords {
    /// With the top left corner of the words at zero. Empty when there is nothing to see of them.
    func halo(_ radius: CGFloat) -> CGPath { LetterHalo.path(around: text, scale: scale, named: source, radius) }
}

/// Halos that were made before. The same words get them again and again, with every line of an answer.
final class LetterHalo: @unchecked Sendable {
    private struct Key: Hashable { let name: String, size: CGSize, scale: CGFloat, radius: CGFloat }

    private static let shared = LetterHalo()
    private static let most = 400
    private let lock = NSLock()
    private var known: [Key: CGPath] = [:]

    /// `name` is what was written and how, because typeset text does not tell.
    static func path(around text: LabelText, scale: CGFloat, named name: String, _ radius: CGFloat) -> CGPath {
        shared.path(text, scale, Key(name: name, size: text.size, scale: scale, radius: radius))
    }

    private func path(_ text: LabelText, _ scale: CGFloat, _ key: Key) -> CGPath {
        if let path = lock.withLock({ known[key] }) { return path }
        let path = LetterMap(text, scale: scale, radius: key.radius).map { $0.outline } ?? CGMutablePath()
        lock.withLock {
            if known.count >= Self.most { known = [:] }
            known[key] = path
        }
        return path
    }
}

/// Words and a rim around them as a small picture, and the line around what is dark in it.
private struct LetterMap {
    private static let scale = 2
    private static let black = CGColor(gray: 0, alpha: 1)

    private let columns: Int, rows: Int
    private let values: [UInt8]
    private let pad: CGFloat

    init?(_ text: LabelText, scale: CGFloat, radius: CGFloat) {
        pad = radius + 4
        let size = CGSize(width: text.size.width * scale + pad * 2, height: text.size.height * scale + pad * 2)
        (columns, rows) = (Int((size.width * CGFloat(Self.scale)).rounded(.up)) + 1, Int((size.height * CGFloat(Self.scale)).rounded(.up)) + 1)
        guard columns > 2, rows > 2, columns < 4000, rows < 2000, let context = CGContext(
            data: nil, width: columns, height: rows, bitsPerComponent: 8, bytesPerRow: columns, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue
        ) else { return nil }
        // Row 0 of the picture is its top, as on paper.
        context.translateBy(x: 0, y: CGFloat(rows))
        context.scaleBy(x: CGFloat(Self.scale), y: -CGFloat(Self.scale))
        context.setAllowsFontSubpixelQuantization(false)
        let rings: [(CGFloat, Int)] = [(0, 1), (radius * 0.5, 6), (radius, 14)]
        for (away, count) in rings {
            for step in 0 ..< count {
                let turn = CGFloat(step) / CGFloat(count) * 2 * .pi
                text.draw(in: context, at: CGPoint(x: pad + away * cos(turn), y: pad + away * sin(turn)), scale: scale, color: Self.black)
            }
        }
        guard let data = context.data else { return nil }
        values = Array(UnsafeRawBufferPointer(start: data, count: columns * rows))
    }

    private func value(_ column: Int, _ row: Int) -> CGFloat {
        guard column >= 0, row >= 0, column < columns, row < rows else { return 0 }
        return CGFloat(values[row * columns + column]) / 255
    }

    /// By marching squares: every little square says how the line crosses it, and all pieces join to rings.
    var outline: CGPath {
        var next: [Int: (to: Int, point: CGPoint)] = [:]
        for row in -1 ..< rows {
            for column in -1 ..< columns {
                for (from, to) in crossings(column, row) { next[from] = (to, point(on: from)) }
            }
        }
        let path = CGMutablePath()
        while let start = next.keys.first {
            var (edge, points) = (start, [CGPoint]())
            while let step = next.removeValue(forKey: edge) {
                points.append(step.point)
                edge = step.to
            }
            guard points.count > 2 else { continue }
            path.addLines(between: points)
            path.closeSubpath()
        }
        return path
    }

    private static let half: CGFloat = 0.5

    /// Each edge between two neighbours has a number: twice that of its upper left corner, and one more when it runs down.
    private func edge(_ column: Int, _ row: Int, isDown: Bool) -> Int { ((row + 2) * (columns + 4) + column + 2) * 2 + (isDown ? 1 : 0) }

    private func point(on edge: Int) -> CGPoint {
        let (place, isDown) = (edge / 2, edge % 2 == 1)
        let (column, row) = (place % (columns + 4) - 2, place / (columns + 4) - 2)
        let (first, second) = (value(column, row), isDown ? value(column, row + 1) : value(column + 1, row))
        let part = abs(second - first) > 1e-6 ? (Self.half - first) / (second - first) : Self.half
        let (x, y) = isDown ? (CGFloat(column), CGFloat(row) + part) : (CGFloat(column) + part, CGFloat(row))
        return CGPoint(x: (x + Self.half) / CGFloat(Self.scale) - pad, y: (y + Self.half) / CGFloat(Self.scale) - pad)
    }

    /// The pieces of the line in one square, with the dark side always on the same hand.
    private func crossings(_ column: Int, _ row: Int) -> [(from: Int, to: Int)] {
        let corners = [value(column, row), value(column + 1, row), value(column + 1, row + 1), value(column, row + 1)].map { $0 > Self.half }
        guard corners.contains(true), corners.contains(false) else { return [] }
        let edges = [edge(column, row, isDown: false), edge(column + 1, row, isDown: true), edge(column, row + 1, isDown: false), edge(column, row, isDown: true)]
        // Around the square: the line comes in where it gets dark and leaves where it gets light again.
        let entries = (0 ..< 4).filter { !corners[$0] && corners[($0 + 1) % 4] }
        return entries.map { entry in
            let exit = (1 ... 3).map { (entry + $0) % 4 }.first { corners[$0] && !corners[($0 + 1) % 4] } ?? entry
            return (edges[entry], edges[exit])
        }
    }
}
