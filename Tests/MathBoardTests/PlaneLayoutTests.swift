import simd
import SwiftUI
import XCTest
@testable import WispCanvas

/// Where everything on a plane is, at the start, on the way and at the end.
final class PlaneLayoutTests: XCTestCase {
    static let usual = CGSize(width: 660, height: 560)
    private static let sizes = [usual, CGSize(width: 560, height: 560), CGSize(width: 900, height: 560), CGSize(width: 380, height: 700)]
    private static let moments = [0, 0.5, 1]

    /// The eight that are also rendered, with their vectors and highlights.
    static let eight = [
        "@vector 1 2 \"v\"\n@matrix 2 1 1 3\n@focus eigen", "@matrix 1 1 0 1", "@vector 2 1 \"v\"\n@matrix 0 -1 1 0", "@matrix 0 1 1 0\n@focus area",
        "@vector 2 1 \"v\"\n@matrix 1/2 1/2 1/2 1/2\n@focus kernel", "@matrix 0 1 0 0", "@matrix 1 -1 1 1\n@focus basis", "@vector 3 -2 \"v\"\n@matrix 20 20 20 -20",
    ]

    private func plane(_ lines: String, in size: CGSize = usual) -> LaidOutPlane { PlaneLayout.layout(live("@board plane \"What it does\"\n" + lines).math, in: size) }

    private func seen(_ plane: LaidOutPlane, at moment: Double) -> [LaidOutPlane.Label] { plane.labels.filter { PlaneInk.opacity(of: $0.shown, at: moment) > 0 } }

    private func text(_ plane: LaidOutPlane, _ id: String) -> CGRect? { plane.labels.first { $0.id == id }?.frame }

    // MARK: Labels

    private func check(_ plane: LaidOutPlane, _ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let sheet = CGRect(origin: .zero, size: plane.size)
        for moment in Self.moments {
            let labels = seen(plane, at: moment)
            for (index, label) in labels.enumerated() {
                XCTAssertTrue(plane.plane.frame.contains(label.frame), "\(name): \(label.id) is outside at \(moment)", file: file, line: line)
                for other in labels.dropFirst(index + 1) {
                    XCTAssertFalse(label.frame.intersects(other.frame), "\(name): \(label.id) is on \(other.id) at \(moment)", file: file, line: line)
                }
            }
        }
        for (index, fact) in plane.lines.enumerated() {
            XCTAssertTrue(sheet.insetBy(dx: -0.5, dy: -0.5).contains(fact.frame), "\(name): \(fact.id) is outside: \(fact.frame)", file: file, line: line)
            XCTAssertFalse(fact.frame.intersects(plane.plane.frame), "\(name): \(fact.id) is on the plane", file: file, line: line)
            for other in plane.lines.dropFirst(index + 1) {
                XCTAssertFalse(fact.frame.intersects(other.frame), "\(name): \(fact.id) is on \(other.id)", file: file, line: line)
            }
        }
        XCTAssertTrue(sheet.contains(plane.plane.frame), name, file: file, line: line)
    }

    func testNoLabelOverlapsAnotherOrLeavesThePlane() {
        for lines in Self.eight { for size in Self.sizes { check(plane(lines, in: size), "\(lines) in \(size)") } }
        var random = ParserTestRandom(state: 21)
        func entry() -> String {
            let (whole, part) = (Int.random(in: -20 ... 20, using: &random), Int.random(in: -9 ... 9, using: &random))
            return ["\(whole)", "\(part)/7", "0", "1", "-0.35"].randomElement(using: &random) ?? "1"
        }
        for _ in 0 ..< 150 {
            let vectors = (0 ..< Int.random(in: 0 ... 4, using: &random)).map { "@vector \(entry()) \(entry()) \"\(["v", "w", "$x_1$", "a long name"][$0])\"" }
            let lines = (vectors + ["@matrix \(entry()) \(entry()) \(entry()) \(entry())"]).joined(separator: "\n")
            check(plane(lines), lines)
        }
    }

    func testTheUsualPlanesHaveAllOfTheirLabels() {
        let always = ["basis0", "basis1", "basis0-start", "basis1-start", "area", "area-start"]
        let vector = ["vector v", "image v"]
        let more = [["line0", "line1"] + vector, ["line0"], vector, ["line0", "line1"], ["image", "kernel"] + vector, ["kernel"], [], ["line0", "line1"] + vector]
        for (lines, own) in zip(Self.eight, more) {
            let ids = Set(plane(lines).labels.map(\.id))
            XCTAssertTrue(ids.isSuperset(of: always + own), "\(lines) lacks \(Set(always + own).subtracting(ids))")
        }
    }

    func testAxesAreNumberedWhenACellIsMoreThanOne() {
        XCTAssertFalse(plane("@matrix 2 1 1 3").labels.contains { $0.id.hasPrefix("tick") })
        let large = plane("@matrix 12 0 3 12")
        XCTAssertGreaterThan(large.plane.step, 1)
        XCTAssertEqual(large.labels.filter { $0.id.hasPrefix("tick") }.count, 2)
    }

    // MARK: The sheet

    func testTheSheetIsTheSameForEveryMatrixAndNeverChanges() {
        for size in Self.sizes {
            let sheets = Set((Self.eight + ["@matrix 0 0 0 0", "@matrix 1 0 0 1", "@matrix 0.333333 1/97 19.5 -1/3"]).map { "\(plane($0, in: size).size)" })
            XCTAssertEqual(sheets.count, 1, "\(size)")
        }
        let sheet = SheetLayout.layout(live("@board plane \"t\"\n" + Self.eight[0]), in: Self.usual)
        XCTAssertEqual(sheet.growing(), sheet)
        XCTAssertEqual(sheet.settled(), sheet)
    }

    func testASmallBoardAsksForMoreRoomAndAnOddOneDoesNotCrash() {
        let small = SheetLayout.layout(live(Self.eight[0]), preferring: CGSize(width: 260, height: 200), upTo: CGSize(width: 1_000, height: 800))
        XCTAssertGreaterThan(small.size.width, 900)
        for size in [CGSize.zero, CGSize(width: 1, height: 1), CGSize(width: 90, height: 3_000), CGSize(width: 3_000, height: 60), CGSize(width: -5, height: 10)] {
            let laidOut = plane(Self.eight[0], in: size)
            _ = PlaneInk(laidOut, .light).all(at: 0.3)
        }
    }

    // MARK: What is shown

    func testTheImagesAreInSightAndFarVectorsAreCut() {
        for lines in Self.eight {
            let plane = plane(lines)
            let map = plane.matrix.map
            for tip in [map.columns.0, map.columns.1, map.columns.0 + map.columns.1, [1, 1]] { XCTAssertTrue(plane.plane.frame.contains(plane.plane.place(tip)), lines) }
        }
        let far = plane("@vector 20 20 \"far\"\n@matrix 1 1 0 1")
        XCTAssertLessThan(far.plane.reach, 4, "one vector does not make everything else tiny")
        XCTAssertNotNil(text(far, "vector far"), "and still has its name at the edge")
        check(far, "far")
        check(plane("@vector 1 1 \"\(String(repeating: "a very long name ", count: 7))\"\n@matrix 1 1 0 1"), "a long name")
    }

    func testAShearShowsOneLineAndARotationSaysThatThereIsNone() {
        let shear = plane("@matrix 1 1 0 1"), rotation = plane("@matrix 0 -1 1 0")
        XCTAssertEqual(shear.facts.eigenlines.map(\.factor.latex), ["1"])
        XCTAssertEqual(shear.labels.filter { $0.tint == .line }.count, 1)
        XCTAssertNil(shear.facts.note)
        XCTAssertTrue(rotation.labels.allSatisfy { $0.tint != .line })
        XCTAssertEqual(rotation.facts.note, "No line stays put.")
        XCTAssertTrue(rotation.lines.contains { $0.id == PlaneLayout.FactID.note })
        XCTAssertTrue(rotation.spokenSummary.contains("No line stays put"), rotation.spokenSummary)
    }

    /// Half a turn moves every direction to the opposite one. What stays is the line.
    func testANoteIsTrueAndFitsOnOneLine() throws {
        let line = LabelText("x", type: .node(.note), width: 100, isCentered: false).size.height
        for (entries, note) in [
            ("-1 0 0 -1", "Lines through 0 stay."), ("2 0 0 2", "Lines through 0 stay."), ("1/20 0 0 1/20", "Lines through 0 stay."),
            ("0 -1 1 0", "No line stays put."), ("1 0 0 1", "Nothing moves."), ("0 0 0 0", "Everything lands on 0."),
        ] {
            for width in stride(from: 560.0, through: 900, by: 20) {
                let plane = plane("@matrix " + entries, in: CGSize(width: width, height: 560))
                XCTAssertEqual(plane.facts.note, note)
                let fact = try XCTUnwrap(plane.lines.first { $0.id == PlaneLayout.FactID.note })
                XCTAssertEqual(fact.frame.height, line, "\(note) at \(width)")
            }
        }
    }

    /// The basis is there anyway. Its arrows get the name, and no second arrow with the same numbers.
    func testAVectorOfTheBasisIsNotDrawnTwice() {
        let named = plane("@vector 1 0 \"e1\"\n@vector 0 1 \"e2\"\n@vector 1 1 \"w\"\n@matrix 2 1 1 2")
        let ids = Set(named.labels.map(\.id))
        XCTAssertTrue(ids.isSuperset(of: ["vector e1", "vector e2", "vector w", "basis0", "basis1", "image w"]), "\(ids)")
        XCTAssertFalse(ids.contains("image e1") || ids.contains("image e2"), "\(ids)")
        func highlights(_ focus: String) -> Int {
            let plane = plane("@vector 1 0 \"e1\"\n@matrix 2 1 1 2\n@focus \(focus)")
            let wash = CanvasTheme.light.accent.opacity(0.3)
            return PlaneInk(plane, .light).all(at: 1).map(\.element).filter { $0.frame == plane.plane.frame }.flatMap(\.parts).filter { if case .fill(_, wash) = $0 { true } else { false } }.count
        }
        XCTAssertEqual(highlights("e1"), 1, "its highlight goes to the arrow that is there")
        XCTAssertEqual(highlights("basis"), 2)
        XCTAssertEqual(highlights("area"), 0)
    }

    func testTheAreaSaysWhatBecameOfTheSquare() {
        for (entries, words) in [
            ("2 1 1 3", "area $5$"), ("0 1 1 0", "area $1$, flipped"), ("1 2 2 4", "flat, area $0$"), ("1/2 0 0 -1/3", "area $1/6$, flipped"),
            ("0.7071 -0.7071 0.7071 0.7071", "area $\\approx 1$"),
        ] {
            XCTAssertEqual(Matrix2(entries)?.facts.area, words)
        }
    }

    func testVoiceOverHearsNumbersAndNoLaTeX() {
        let summary = plane(Self.eight[0]).spokenSummary
        for part in ["What it does", "One across goes to 2, 1", "One up goes to 1, 3", "Determinant 5", "trace 5", "v goes to 4, 7"] {
            XCTAssertTrue(summary.contains(part), summary)
        }
        let rounded = plane("@vector 1/3 2 \"v\"\n@matrix 0.5 0.3 0.2 0.1").spokenSummary
        for part in ["Determinant −0.01", "eigenvalues about −0.016, 0.62", "v goes to about 0.77, 0.27"] { XCTAssertTrue(rounded.contains(part), rounded) }
        for lines in Self.eight { XCTAssertFalse(plane(lines).spokenSummary.contains { "$\\{}".contains($0) }, plane(lines).spokenSummary) }
    }

    // MARK: Ink

    func testInkStaysOnTheSheetAndStartsWithNothingDone() throws {
        for lines in Self.eight {
            let plane = plane(lines)
            let ink = PlaneInk(plane, .light)
            for moment in [0, 0.2, 0.5, 0.8, 1] {
                for (element, _) in ink.all(at: moment) where element.frame == plane.plane.frame {
                    for part in element.parts {
                        guard case let .fill(path, _) = part, !path.isEmpty else { continue }
                        XCTAssertTrue(plane.plane.frame.insetBy(dx: -6, dy: -6).contains(path.boundingBoxOfPath), "\(lines) at \(moment): \(path.boundingBoxOfPath)")
                    }
                }
            }
        }
    }

    func testALineIsCutAtTheEdgeAndAFlatOneBecomesADot() {
        let frame = CGRect(x: 0, y: 0, width: 100, height: 100)
        let stroke = PlaneStroke(line: 400, weight: 2, seed: "a")
        func bounds(_ start: CGPoint, _ end: CGPoint) -> CGRect {
            let path = CGMutablePath()
            stroke.add(to: path, from: start, to: end, within: frame)
            return path.isEmpty ? .null : path.boundingBoxOfPath
        }
        XCTAssertTrue(frame.insetBy(dx: -3, dy: -3).contains(bounds(CGPoint(x: -300, y: 40), CGPoint(x: 500, y: 60))))
        XCTAssertGreaterThan(bounds(CGPoint(x: -300, y: 40), CGPoint(x: 500, y: 60)).width, 98)
        XCTAssertTrue(bounds(CGPoint(x: -10, y: 0), CGPoint(x: -10, y: 100)).isNull)
        XCTAssertLessThan(bounds(CGPoint(x: 50, y: 50), CGPoint(x: 50, y: 50)).width, 4)
        XCTAssertTrue(bounds(CGPoint(x: 150, y: 50), CGPoint(x: 150, y: 50)).isNull)
        XCTAssertEqual(PlaneStroke.part(from: CGPoint(x: -100, y: 50), to: CGPoint(x: 100, y: 50), within: frame), 0.5 ... 1)
    }

    /// The limit is for a release build: `swift test -c release -Xswiftc -enable-testing --filter PlaneLayoutTests`. Counted in time
    /// of the processor, because the clock on the wall also counts what else the Mac is busy with.
    func testAFrameTakesUnderFourMilliseconds() throws {
        let scale: CGFloat = 2
        let vectors = "@vector 1 2 \"v\"\n@vector -2 1 \"w\"\n@vector 2 -1 \"x\"\n@vector -1 -2 \"y\"\n"
        for lines in Self.eight + ["1/4 0 0 1/4", "2 5 1 3", "5 2 2 1", "20 19 19 18", "1/20 0 0 1/20"].map({ vectors + "@matrix " + $0 }) {
            let plane = plane(lines)
            let ink = PlaneInk(plane, .light)
            let background = try XCTUnwrap(ink.background(displayScale: scale))
            let context = try XCTUnwrap(CGContext(
                data: nil, width: Int(plane.size.width * scale), height: Int(plane.size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
            ))
            let times = (0 ..< 48).map { frame in
                Self.processorTime {
                    context.draw(background.image, in: CGRect(origin: .zero, size: CGSize(width: background.image.width, height: background.image.height)))
                    context.saveGState()
                    context.concatenate(CGAffineTransform(a: scale, b: 0, c: 0, d: -scale, tx: 0, ty: plane.size.height * scale))
                    ink.draw(in: context, at: Double(frame) / 47)
                    context.restoreGState()
                }
            }
            let usual = times.sorted()[times.count / 2]
            print(String(format: "a frame takes %.2f ms: ", usual) + lines.replacingOccurrences(of: "\n", with: " "))
            #if !DEBUG
            XCTAssertLessThan(usual, 4, lines)
            #endif
        }
    }

    /// In milliseconds, of this thread alone.
    private static func processorTime(_ work: () -> Void) -> Double {
        func now() -> Double {
            var time = timespec()
            clock_gettime(CLOCK_THREAD_CPUTIME_ID, &time)
            return Double(time.tv_sec) * 1_000 + Double(time.tv_nsec) / 1_000_000
        }
        let start = now()
        work()
        return now() - start
    }
}
