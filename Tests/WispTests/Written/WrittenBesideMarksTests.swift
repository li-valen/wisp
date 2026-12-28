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
        let context = try XCTUnwrap(CGContext(
            data: nil, width: Int(screen.width), height: Int(screen.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(.white)
        context.fill(screen)
        context.setFillColor(.black)
        for x in stride(from: first.minX, to: first.maxX, by: 5) { context.fill(CGRect(x: x, y: first.minY, width: 2, height: first.height)) }
        let page = WrittenGround.Page(frame: screen, texture: try XCTUnwrap(ScreenTexture(try XCTUnwrap(context.makeImage()), size: screen.size)))
        XCTAssertGreaterThan(page.texture.edges(in: inPicture), 100)
        XCTAssertLessThan(place([page]).intersection(first).area, first.area * 0.1)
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
