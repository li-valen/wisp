import Combine
import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// With the sound off, a slip stands beside the ember that has just drawn a mark, and the mark has a label there, too. All three have to be seen.
@MainActor
final class WrittenBesideMarksTests: XCTestCase {
    private static let texts = ["Click it.", "That number is the total of all the weeks above it, and it is larger than the one from the same month a year ago."]
    private var jobs: [PenJob] = []

    /// Draws this for the voice, and tells what the slip has to keep off then.
    private func drawn(_ line: String) throws -> (drawings: Drawings, ground: WrittenGround, job: PenJob) {
        let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { CGPoint(x: -9000, y: -9000) })
        drawings.voice = { 0 }
        _ = drawings.begin(question: "What is this?", on: TwoDisplays.pictures(), isDrawing: true)
        drawings.onDraw = { [unowned self] in jobs += [$0]; return 0 }
        _ = drawings.words(in: line + "\nHere it is.\n")
        var last = WrittenGround()
        let slip = WrittenVoice.Slip(text: try XCTUnwrap(SlipText.pieces(of: Self.texts[0]).first))
        drawings.ground(under: Just(slip)).sink { last = $0.ground }.cancel()
        return (drawings, last, try XCTUnwrap(jobs.last))
    }

    private func frame(of look: WrittenSlip.Look, beside ember: CGPoint) -> CGRect {
        let (size, offset) = (look.slip.text.size, look.spot.offset)
        return CGRect(x: ember.x + offset.width - size.width / 2, y: ember.y - offset.height - size.height / 2, width: size.width, height: size.height)
    }

    private static let marks = [260, 700, 1250].flatMap { x in
        [120, 460, 860].flatMap { y in
            ["@circle \(x) \(y) 160 24 \"this one\"", "@circle \(x) \(y) 26 26 \"Share\"", "@box \(x) \(y) 200 90 \"the chart\"", "@marker \(x) \(y) 200 18 \"here\"",
             "@step 2 \(x) \(y) \"then this\"", "@circle \(x) \(y) 160 24"]
        }
    }

    func testItCoversNeitherTheEmberNorTheLabelAndHardlyEverTheMark() throws {
        let screen = TwoDisplays.laptop.frame, away = CGPoint(x: -9000, y: -9000)
        for mark in Self.marks {
            let (drawings, ground, job) = try drawn(mark)
            XCTAssertEqual(job.label == nil, !mark.contains("\""), mark)
            let area = try XCTUnwrap(drawings.screens[0].markedAreas.first).insetBy(dx: DrawnScreen.labelRoom, dy: DrawnScreen.labelRoom)
            let motion = CompanionMotion.resting(at: away).departing(toDraw: job, isMotionReduced: false).motion
            for text in Self.texts.flatMap({ SlipText.pieces(of: $0) }) {
                let look = motion.look(of: .init(text: text), saying: nil, home: away, in: screen, on: ground, after: nil, pointer: away)
                let slip = frame(of: look, beside: motion.goal(home: away))
                XCTAssertEqual(motion.goal(home: away), job.rest, "where the ember will be, and not where its pen begins")
                XCTAssertTrue(screen.contains(slip), "\(mark): \(slip)")
                XCTAssertFalse(slip.intersects(CGRect(x: job.rest.x - 9, y: job.rest.y - 12, width: 18, height: 24)), "\(mark): it hides the ember")
                if let label = job.label { XCTAssertFalse(slip.intersects(label), "\(mark): it hides \(label)") }
                XCTAssertLessThan(slip.intersection(area).area, max(area.area * 0.1, 20), "\(mark): it hides the mark \(area), label \(job.label ?? .zero), ember \(job.rest), slip \(slip)")
            }
        }
    }

    /// "I'll copy it when it is all there." hangs in the bubble meanwhile, wherever there is room for it.
    func testAMessageKeepsOffTheLabelAndTheSlipOffBoth() throws {
        let screen = TwoDisplays.laptop.frame, away = CGPoint(x: -9000, y: -9000), words = "I'll copy it when it is all there."
        for mark in Self.marks where mark.contains("\"") {
            let (_, ground, job) = try drawn(mark), perch = Perch(resting: job), label = try XCTUnwrap(job.label)
            let message = SlipPlacement.label(words, at: perch.placement(in: screen), beside: perch.center)
            XCTAssertTrue(screen.contains(message), mark)
            if perch.center.x > 300, perch.center.x < screen.maxX - 300 { XCTAssertFalse(message.intersects(label), "\(mark): \(message) is on \(label)") }
            for text in Self.texts.flatMap({ SlipText.pieces(of: $0) }) {
                let motion = CompanionMotion.resting(at: away).departing(toDraw: job, isMotionReduced: false).motion
                let look = motion.look(of: .init(text: text), saying: words, home: away, in: screen, on: ground, after: nil, pointer: away)
                let slip = frame(of: look, beside: job.rest)
                XCTAssertTrue(screen.contains(slip), mark)
                XCTAssertFalse(slip.intersects(label) || slip.intersects(message), "\(mark): \(slip) is on \(label) or \(message)")
            }
        }
    }

    /// "Also fill in emissions" stood on the red words under the field, with free room to the right of it.
    func testItRatherStandsOnBlankPaperThanOnWords() throws {
        let screen = TwoDisplays.laptop.frame, away = CGPoint(x: -9000, y: -9000), text = try XCTUnwrap(SlipText.pieces(of: Self.texts[1]).first)
        let (_, ground, job) = try drawn("@circle 700 460 160 24 \"this one\""), motion = CompanionMotion.resting(at: away).departing(toDraw: job, isMotionReduced: false).motion
        func place(_ pages: [WrittenGround.Page]) -> CGRect {
            var ground = ground
            ground.pages = pages
            return frame(of: motion.look(of: .init(text: text), saying: nil, home: away, in: screen, on: ground, after: nil, pointer: away), beside: job.rest)
        }
        let first = place([]), inPicture = CGRect(x: first.minX, y: screen.maxY - first.maxY, width: first.width, height: first.height)
        let page = try page(on: screen, with: stride(from: inPicture.minX, to: inPicture.maxX, by: 5).map { CGRect(x: $0, y: inPicture.minY, width: 2, height: inPicture.height) })
        XCTAssertGreaterThan(page.texture.edges(in: inPicture), 100)
        XCTAssertLessThan(place([page]).intersection(first).area, first.area * 0.1)
    }

    /// Near the edge of the screen its place under the label would be cut off, so it stood on the red words over the field.
    func testNearTheEdgeItMovesInsideRatherThanOntoWords() throws {
        let lines = [CGRect(x: 180, y: 350, width: 146, height: 14), CGRect(x: 180, y: 371, width: 234, height: 14), CGRect(x: 180, y: 448, width: 118, height: 14)]
        try assertHidesLittle(
            of: lines, "Your registration has spaces,", ember: CGPoint(x: 165, y: 576), label: CGRect(x: 25, y: 562, width: 124, height: 28),
            ring: CGRect(x: 190, y: 560, width: 100, height: 31)
        )
    }

    /// "Also fill in emissions" stood under its label and on the red words there, with free paper to the right of it.
    func testWithWordsOverAndUnderTheLabelItStandsBeyondIt() throws {
        let lines = [CGRect(x: 180, y: 528, width: 420, height: 13), CGRect(x: 180, y: 608, width: 338, height: 14), CGRect(x: 288, y: 635, width: 205, height: 14)]
        try assertHidesLittle(
            of: lines, "Also fill in emissions, from field V.7 of your registration document.", ember: CGPoint(x: 353, y: 402),
            label: CGRect(x: 369, y: 388, width: 93, height: 28), ring: CGRect(x: 172, y: 380, width: 166, height: 46)
        )
    }

    /// - Parameter lines: What is written on the page, in its picture. Everything else is on the screen.
    private func assertHidesLittle(of lines: [CGRect], _ words: String, ember: CGPoint, label: CGRect, ring: CGRect, line: UInt = #line) throws {
        let screen = TwoDisplays.laptop.frame, away = CGPoint(x: -9000, y: -9000), drawn = try drawn("@circle 188 397 86 22 \"this one\"").job
        let job = PenJob(pen: drawn.pen, rest: ember, lean: drawn.lean, limit: drawn.limit, label: label)
        let letters = lines.flatMap { line in stride(from: line.minX, to: line.maxX, by: 5).map { CGRect(x: $0, y: line.minY, width: 2, height: line.height) } }
        let ground = WrittenGround(marks: [ring], pages: [try page(on: screen, with: letters)]), text = try XCTUnwrap(SlipText.pieces(of: words).first)
        let motion = CompanionMotion.resting(at: away).departing(toDraw: job, isMotionReduced: false).motion
        let slip = frame(of: motion.look(of: .init(text: text), saying: nil, home: away, in: screen, on: ground, after: nil, pointer: away), beside: ember)
        XCTAssertTrue(screen.contains(slip), line: line)
        XCTAssertFalse(slip.intersects(label) || slip.intersects(ring), "\(slip)", line: line)
        XCTAssertLessThanOrEqual(max(slip.maxX - ember.x, ember.x - slip.minX) + 5, CompanionMetrics.stageSize.width / 2, "nothing beyond that can be seen", line: line)
        let hidden = lines.reduce(0) { $0 + CGRect(x: $1.minX, y: screen.maxY - $1.maxY, width: $1.width, height: $1.height).intersection(slip).area }
        XCTAssertLessThan(hidden, slip.area * 0.12, "\(slip)", line: line)
    }

    /// The room around a mark is kept for its label. It counted as much as the line, so slips went onto words to keep off nothing.
    func testAMarkIsAsLargeAsItsLine() throws {
        let ground = try drawn("@circle 700 460 160 24 \"this one\"").ground, scale = 1512.0 / 1600, screen = TwoDisplays.laptop.frame
        let circled = CGRect(x: 700 * scale, y: screen.maxY - 484 * scale, width: 160 * scale, height: 24 * scale)
        let mark = try XCTUnwrap(ground.marks.first { $0.contains(circled) })
        XCTAssertTrue(circled.insetBy(dx: -12, dy: -12).contains(mark), "\(mark) \(circled)")
        XCTAssertTrue(ground.rooms.contains { $0.contains(circled.insetBy(dx: -30, dy: -30)) })
    }

    /// A white page with these in black, as places in its picture.
    private func page(on screen: CGRect, with ink: [CGRect]) throws -> WrittenGround.Page {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: Int(screen.width), height: Int(screen.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(.white)
        context.fill(CGRect(origin: .zero, size: screen.size))
        context.setFillColor(.black)
        ink.forEach { context.fill(CGRect(x: $0.minX, y: screen.height - $0.maxY, width: $0.width, height: $0.height)) }
        return WrittenGround.Page(frame: screen, texture: try XCTUnwrap(ScreenTexture(try XCTUnwrap(context.makeImage()), size: screen.size)))
    }

    /// It does not hop when the pen begins, or when the ember has come to rest.
    func testItHasOnePlaceForTheWholeWay() throws {
        let (_, ground, job) = try drawn(Self.marks[7]), home = CGPoint(x: 1000, y: 200), text = SlipText.pieces(of: Self.texts[1])[0]
        var motion = CompanionMotion.resting(at: home).departing(toDraw: job, isMotionReduced: false).motion, spots: [WrittenPlace.Spot] = [], modes = Set<String>()
        XCTAssertFalse(CompanionMotion.resting(at: home).isDrawing)
        while !motion.isPerched {
            XCTAssertTrue(motion.isDrawing, "No slip is there until it rests, or that would swing along with the pen")
            motion = motion.advanced(by: 1 / 60, home: home, isMotionReduced: false)
            spots += [motion.look(of: .init(text: text), saying: nil, home: home, in: TwoDisplays.laptop.frame, on: ground, after: nil, pointer: .zero).spot]
            if case .drawing = motion.mode { modes.insert("draws") }
        }
        XCTAssertEqual(modes, ["draws"])
        XCTAssertFalse(motion.isDrawing)
        let point = Perch(target: CGPoint(x: 300, y: 300), label: "Save", screen: TwoDisplays.laptop.frame)
        XCTAssertFalse(motion.departing(for: point).isDrawing, "To a place it flies along")
        XCTAssertTrue(spots.allSatisfy { $0 == spots[0] })
    }

    /// What has made room for another mark, or has not come yet, is not in the way.
    func testOnlyWhatCanBeSeenIsInTheWay() throws {
        let (drawings, ground, job) = try drawn("@circle 260 120 160 24 \"this one\"\nOne two three.\n@circle 700 460 160 24 \"that one\"")
        XCTAssertEqual(drawings.screens[0].marks.count, 2)
        XCTAssertEqual(ground.marks.count, 2, "the mark, and the ember with its label")
        XCTAssertTrue(ground.marks.contains { $0.contains(job.rest) })
    }
}
