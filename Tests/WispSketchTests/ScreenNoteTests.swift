import CoreGraphics
@testable import WispCanvas
import XCTest
@testable import WispSketch
@testable import WispVisuals

final class ScreenNoteTests: XCTestCase {
    private let ground = ScreenGround(size: MadeUpScreen.size)

    private func plan(_ kind: ScreenNote.Kind, _ area: CGRect, _ label: String = "", on ground: ScreenGround? = nil) throws -> ScreenPlan {
        try XCTUnwrap(ScreenPlan(ScreenNote(kind, area, label: label), on: ground ?? self.ground))
    }

    // MARK: - Lines

    func testReadsItsLines() {
        XCTAssertEqual(ScreenNote(line: "@spotlight 10 20 300 40 \"Here\""), ScreenNote(.spotlight, CGRect(x: 10, y: 20, width: 300, height: 40), label: "Here"))
        XCTAssertEqual(ScreenNote(line: "@zoom 10 20 30 40 s2"), ScreenNote(.zoom, CGRect(x: 10, y: 20, width: 30, height: 40), screen: 2))
        XCTAssertEqual(ScreenNote(line: "@after 1 2 3 4 \"They are\" s1")?.label, "They are")
        for kind in ScreenNote.Kind.allCases { XCTAssertNotNil(ScreenNote(line: "@\(kind) 1 2 3 4 \"a\"")) }
    }

    func testDropsWhatIsWrong() {
        let wrong = ["spotlight 1 2 3 4", "@spotlight 1 2 3", "@spotlight 1 2 3 4 5", "@spotlight 1 2 0 4", "@spotlight nan 2 3 4", "@spotlight 1 2 3 4 \"a", "@after 1 2 3 4",
                     "@circle 1 2 3 4", "@zoom 1 2 3 4 s99", "@zoom 1 2 3 4 \"a\" \"b\"", "", "@", "@zoom 1e9 2 3 4", "@zoom 9999999 2 3 4"]
        for line in wrong { XCTAssertNil(ScreenNote(line: line), line) }
    }

    // MARK: - Places

    func testMeasuresInPixelsOfTheScreenshot() throws {
        let half = ScreenGround(size: MadeUpScreen.size, screenshot: CGSize(width: 640, height: 400))
        let plan = try plan(.bracket, CGRect(x: 100, y: 100, width: 50, height: 60), on: half)
        XCTAssertEqual(plan.target, CGRect(x: 200, y: 200, width: 100, height: 120))
        XCTAssertNil(ScreenPlan(ScreenNote(.zoom, CGRect(x: 5000, y: 10, width: 20, height: 20)), on: ground))
    }

    /// Wherever it is, a note is on the screen and does not cover what it is about.
    func testStaysOnTheScreenAndOffItsArea() throws {
        let places: [CGFloat] = [0, 0.3, 0.6, 1]
        for kind in ScreenNote.Kind.allCases {
            for size in [CGSize(width: 24, height: 24), CGSize(width: 260, height: 24), CGSize(width: 300, height: 200)] {
                for (x, y) in places.flatMap({ x in places.map { (x, $0) } }) {
                    let area = CGRect(x: x * (1280 - size.width), y: y * (800 - size.height), width: size.width, height: size.height)
                    let plan = try plan(kind, area, "A few words")
                    for zone in plan.zones.dropFirst() {
                        XCTAssertTrue(ground.bounds.insetBy(dx: -6, dy: -6).contains(zone), "\(kind) at \(area) leaves the screen: \(zone)")
                        XCTAssertFalse(area.insetBy(dx: 1, dy: 1).intersects(zone), "\(kind) covers \(area): \(zone)")
                    }
                }
            }
        }
    }

    func testMakesSmallThingsLarger() throws {
        guard case let .zoom(slip) = try plan(.zoom, MadeUpScreen.icon).shape else { return XCTFail("no slip") }
        XCTAssertGreaterThan(slip.width, 120)
        guard case let .zoom(line) = try plan(.zoom, MadeUpScreen.formula).shape else { return XCTFail("no slip") }
        XCTAssertGreaterThan(line.width, MadeUpScreen.formula.width * 2)
        XCTAssertLessThan(line.width, 1280 * 0.45)
        XCTAssertNil(ScreenPlan(ScreenNote(.zoom, CGRect(x: 0, y: 0, width: 900, height: 600)), on: ground), "it is large already")
    }

    func testBracesHoldRowsFromBelowAndBlocksFromTheSide() throws {
        guard case let .bracket(row) = try plan(.bracket, MadeUpScreen.sentence).shape, case let .bracket(block) = try plan(.bracket, MadeUpScreen.loop).shape else { return XCTFail("no brace") }
        XCTAssertGreaterThan(row.map(\.y).min() ?? 0, MadeUpScreen.sentence.maxY)
        XCTAssertGreaterThan(block.map(\.x).min() ?? 0, MadeUpScreen.loop.maxX)
    }

    func testANewNoteKeepsClearOfTheOthers() throws {
        let notes = [ScreenNote(.zoom, MadeUpScreen.formula, label: "One"), ScreenNote(.zoom, MadeUpScreen.sentence, label: "Two"), ScreenNote(.bracket, MadeUpScreen.loop, label: "Three")]
        let image = try MadeUpScreen(isDark: false).image(scale: 1)
        let sheets = notes.indices.map { ScreenSheet(Array(notes[...$0]), on: ground) { _, _ in image } }
        XCTAssertEqual(sheets[2].plans.prefix(2).map(\.zones), sheets[1].plans.map(\.zones), "what comes later moves nothing")
        let own = sheets[2].plans.map(\.zones)
        for (index, zones) in own.enumerated() {
            for other in own[..<index].flatMap({ $0 }) { XCTAssertFalse(zones.dropFirst().contains { $0.intersects(other) }, "\(index)") }
        }
    }

    func testAPictureIsNeeded() {
        let notes = [ScreenNote(.zoom, MadeUpScreen.icon), ScreenNote(.before, MadeUpScreen.table), ScreenNote(.spotlight, MadeUpScreen.table)]
        let sheet = ScreenSheet(notes, on: ground)
        XCTAssertEqual(sheet.unseen, Array(notes.prefix(2)))
        XCTAssertEqual(sheet.plans.count, 1)
        XCTAssertTrue(ScreenSheet(notes, on: ground, screen: 2).isEmpty)
    }

    /// The far parts and the near one cover the screen exactly once, and the light is not touched.
    func testDimsEverythingButTheLight() throws {
        let sheet = ScreenSheet([ScreenNote(.spotlight, MadeUpScreen.button), ScreenNote(.spotlight, MadeUpScreen.formula)], on: ground)
        let dimming = try XCTUnwrap(Dimming(sheet.lights, on: ground.bounds))
        let area = (dimming.far + [dimming.near]).reduce(0) { $0 + $1.width * $1.height }
        XCTAssertEqual(area, 1280 * 800, accuracy: 0.01)
        let image = try picture(ground.size, scale: 1) { dimming.draw(in: $0) }
        XCTAssertEqual(try strength(image, at: MadeUpScreen.button.center), 0)
        XCTAssertEqual(try strength(image, at: MadeUpScreen.formula.center), 0)
        XCTAssertEqual(try strength(image, at: CGPoint(x: 20, y: 20)), 0.28, accuracy: 0.02, "the page can still be read")
        XCTAssertEqual(try strength(image, at: CGPoint(x: dimming.near.minX + 1, y: dimming.near.maxY - 2)), 0.28, accuracy: 0.02, "no edge can be seen")
        // It gets dark little by little, over some twenty points.
        let below = sheet.lights[1].maxY, dark = try stride(from: 0, through: 30, by: 2).map { try strength(image, at: CGPoint(x: MadeUpScreen.formula.midX, y: below + CGFloat($0))) }
        XCTAssertEqual(dark, dark.sorted())
        XCTAssertFalse(zip(dark, dark.dropFirst()).contains { $1 - $0 > 0.06 }, "\(dark)")
        XCTAssertLessThan(dark[5], 0.2)
    }

    /// Nothing but the light and its label: no line around it, and an enlarged part has no frame, no rim and no lines to its words.
    func testNotesHaveNoFrames() throws {
        func lines(_ note: ScreenNote) throws -> Int {
            let sheet = ScreenSheet([note], on: ground) { _, _ in try? MadeUpScreen(isDark: false).image(scale: 1) }
            XCTAssertEqual(sheet.plans.count, 1)
            return sheet.layers.filter { if case let .ink(mark) = $0, case .pen = mark.content { true } else { false } }.count
        }
        XCTAssertEqual(try lines(ScreenNote(.spotlight, MadeUpScreen.table, label: "One")), 0)
        XCTAssertEqual(try lines(ScreenNote(.zoom, MadeUpScreen.formula, label: "Two")), MarkLook.layers(.coral).count, "one line around the words, with its glow")
    }

    /// It has to be there within a tenth of a second of its line. This is a build for tests on a Mac that may be busy, so the app is several times
    /// faster: 43 ms on a quiet one even so.
    func testIsReadyInNoTime() throws {
        let image = try MadeUpScreen(isDark: false).image()
        let notes = [ScreenNote(.spotlight, MadeUpScreen.table, label: "One"), ScreenNote(.zoom, MadeUpScreen.formula, label: "Two"), ScreenNote(.bracket, MadeUpScreen.loop, label: "Three")]
        let times = try (0 ..< 5).map { _ in
            try ContinuousClock().measure {
                let sheet = ScreenSheet(notes, on: ground) { _, _ in image }
                _ = try picture(ground.size) { sheet.draw(in: $0) }
            }
        }.sorted()
        print("MEASURE three notes, worked out and drawn at 2x: \(times[2])")
        XCTAssertLessThan(times[2], .milliseconds(300))
    }

    private func strength(_ image: CGImage, at point: CGPoint) throws -> Double {
        let data = try XCTUnwrap(image.dataProvider?.data as Data?)
        return Double(data[Int(point.y) * image.bytesPerRow + Int(point.x) * 4 + 3]) / 255
    }
}

private extension CGRect {
    var center: CGPoint { CGPoint(x: midX, y: midY) }
}
