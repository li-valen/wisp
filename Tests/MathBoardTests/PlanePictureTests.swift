import XCTest
@testable import WispCanvas

/// What is really on the paper, read from its pixels. The picture has to say what the numbers next to it say.
final class PlanePictureTests: XCTestCase {
    private static let theme = CanvasTheme.light

    private func plane(_ lines: String) -> LaidOutPlane { PlaneLayout.layout(live("@board plane \"t\"\n" + lines).math, in: PlaneLayoutTests.usual) }

    /// The pixels of one moment, on paper, one for each point.
    private struct Picture {
        let rows: [UInt8]
        let width: Int

        init(_ plane: LaidOutPlane, at moment: Double) throws {
            let ink = try XCTUnwrap(PlaneInk(plane, PlanePictureTests.theme).picture(at: moment, displayScale: 1))
            let (width, height) = (Int(plane.size.width), Int(plane.size.height))
            let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
            let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space, bitmapInfo: info))
            context.setFillColor(PlanePictureTests.theme.paper.cgColor)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.draw(ink.image, in: CGRect(x: ink.frame.minX, y: CGFloat(height) - ink.frame.maxY, width: ink.frame.width, height: ink.frame.height))
            let data = try XCTUnwrap(context.data)
            (rows, self.width) = (Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: width * height * 4)), width)
        }

        private func pixels(in area: CGRect) -> [(Double, Double, Double)] {
            (Int(area.minY) ..< Int(area.maxY)).flatMap { y in
                (Int(area.minX) ..< Int(area.maxX)).map { x in
                    let start = (y * width + x) * 4
                    return (Double(rows[start]) / 255, Double(rows[start + 1]) / 255, Double(rows[start + 2]) / 255)
                }
            }
        }

        /// How many pixels are at least as dark as this color.
        func count(asDarkAs color: InkColor, in area: CGRect) -> Int { pixels(in: area).filter { $0.0 + $0.1 + $0.2 <= color.red + color.green + color.blue }.count }

        func count(of color: InkColor, in area: CGRect) -> Int {
            pixels(in: area).filter { max(abs($0.0 - color.red), abs($0.1 - color.green), abs($0.2 - color.blue)) < 0.06 }.count
        }
    }

    /// The parts of the square, so many to a side, that have no line of the moving grid on them.
    private func bareParts(_ plane: LaidOutPlane, at moment: Double, of count: Int = 8) throws -> [String] {
        let picture = try Picture(plane, at: moment)
        let square = plane.plane.frame.insetBy(dx: 4, dy: 4)
        let side = square.width / CGFloat(count)
        // Darker than the hairlines that stay behind, whose axes have about a quarter of the ink.
        let gray = Self.theme.paper.mixed(with: Self.theme.ink, by: 0.29)
        return (0 ..< count * count).compactMap { index in
            let (column, row) = (index % count, index / count)
            let part = CGRect(x: square.minX + CGFloat(column) * side, y: square.minY + CGFloat(row) * side, width: side, height: side)
            return picture.count(asDarkAs: gray, in: part) > 2 ? nil : "\(column), \(row)"
        }
    }

    // MARK: The grid

    /// A map that can be undone reaches every point, so no part of the square may be bare in the end.
    func testAMapThatCanBeUndoneFillsTheSquare() throws {
        for entries in ["2 5 1 3", "5 2 2 1", "1 5 0 1", "1 0 5 1", "1 2 3 4", "1 4 0 1", "1/20 0 0 1/20", "0.5 0.3 0.2 0.1", "20 19 19 18"] {
            XCTAssertEqual(try bareParts(plane("@matrix " + entries), at: 1), [], entries)
        }
        // The cells of these are larger.
        for entries in ["2 1 1 3", "20 20 20 -20", "12 0 3 12"] { XCTAssertEqual(try bareParts(plane("@matrix " + entries), at: 1, of: 4), [], entries) }
    }

    func testAPlaneThatTurnsHasNoBareCornersOnTheWay() throws {
        for entries in ["0 -1 1 0", "-1 0 0 -1", "3/5 -4/5 4/5 3/5"] {
            let plane = plane("@matrix " + entries)
            for moment in [0, 0.35, 0.5, 0.7, 1] { XCTAssertLessThanOrEqual(try bareParts(plane, at: moment).count, 4, "\(entries) at \(moment)") }
        }
    }

    func testAFlatMapStillShowsALine() throws {
        for entries in ["1 1 1 1", "1/2 1/2 1/2 1/2", "0 1 0 0", "1/20 1/20 1/20 1/20"] {
            XCTAssertGreaterThan(try bareParts(plane("@matrix " + entries), at: 1).count, 20, entries)
        }
    }

    // MARK: Arrows

    /// How much of each arrow of the basis is to be seen.
    private func basis(_ lines: String) throws -> (first: Int, second: Int) {
        let plane = plane(lines)
        let picture = try Picture(plane, at: 1)
        return (picture.count(of: Self.theme.coral.tint, in: plane.plane.frame), picture.count(of: Self.theme.sage.ink, in: plane.plane.frame))
    }

    func testNoArrowHidesAnotherOne() throws {
        for lines in ["@matrix 1 1 1 1", "@matrix 1/2 1/2 1/2 1/2", "@matrix 1 2 1 2", "@matrix 2 1 2 1", "@matrix 3 3 0 0", "@matrix -1 -1 2 2"] {
            let (first, second) = try basis(lines)
            XCTAssertGreaterThan(first, 60, lines)
            XCTAssertGreaterThan(second, 60, lines)
        }
        // A vector that lands on the arrow of the basis, and one that ends before it does.
        for (vector, area) in [("1/2 1/2", CGPoint(x: 1, y: 1)), ("1/2 0", CGPoint(x: 0.4, y: 0.4))] {
            let plane = plane("@vector \(vector) \"v\"\n@matrix 1 1 1 1")
            let spot = CGRect(center: plane.plane.place([Double(area.x), Double(area.y)]), size: CGSize(width: 40, height: 40))
            XCTAssertGreaterThan(try Picture(plane, at: 1).count(of: Self.theme.ink, in: spot), 15, vector)
        }
    }

    func testAnArrowThatNothingLiesOnHasItsUsualWidth() throws {
        let (alone, met) = (try basis("@matrix 1 -1 1 1"), try basis("@matrix 1 1 1 1"))
        XCTAssertLessThan(alone.first, 900)
        XCTAssertLessThan(met.second, alone.second * 3 / 2, "the one on top does not grow")
    }
}
