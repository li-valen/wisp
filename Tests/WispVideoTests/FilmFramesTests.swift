import CoreGraphics
import WispCanvas
import WispVisuals
import XCTest
@testable import WispVideo

final class FilmFramesTests: XCTestCase {
    private func image(_ frames: FilmFrames, _ moment: FilmMoment) throws -> CGImage {
        let context = try XCTUnwrap(FilmFrames.context(width: frames.width, height: frames.height))
        frames.draw(moment, in: context)
        return try XCTUnwrap(context.makeImage())
    }

    func testTheLastFrameIsTheStillPicture() throws {
        let scene = try scene(Answer.slide)
        let frames = try FilmFrames(scene, scale: 2, hasCaptions: true)
        let last = try image(frames, FilmMoment(time: scene.length))
        let still = try BoardPicture(.stage(scene), title: "Dot").image(scale: 2)
        XCTAssertEqual(last.width, still.width)
        XCTAssertEqual(last.height, still.height)
        // Inside of the edge of the paper. Letters may stand a quarter of a pixel elsewhere, see VISUALS.md.
        let inside = CGRect(x: 40, y: 200, width: still.width - 80, height: still.height - 400)
        let pairs = zip(last.pixels(in: inside), still.pixels(in: inside))
        XCTAssertLessThan(pairs.filter { abs(Int($0) - Int($1)) > 3 }.count, 700)
    }

    func testThePaperFillsTheWholeFrame() throws {
        let frames = try FilmFrames(try scene(Answer.slide), scale: 3, hasCaptions: true)
        let frame = try image(frames, FilmMoment(time: 0))
        let paper = [0xFF, 0xF4, 0xE8], shade = [0xFD, 0xEB, 0xDA]
        XCTAssertLessThanOrEqual(difference(frame.color(0, 0), paper), 1)
        XCTAssertLessThanOrEqual(difference(frame.color(frame.width - 1, frame.height - 1), shade), 1)
        // No line around it: every step along a row through the edge is as small as that of the light on the paper.
        for x in 0 ..< 40 { XCTAssertLessThanOrEqual(difference(frame.color(x, 700), frame.color(x + 1, 700)), 1, "at \(x)") }
        for x in 0 ..< 60 { XCTAssertLessThanOrEqual(difference(frame.color(x, x), frame.color(x + 1, x + 1)), 1, "at \(x)") }
    }

    func testNoPixelIsClearAndSizesAreEven() throws {
        let frames = try FilmFrames(try XCTUnwrap(try plane().picture), scale: 1.3, hasCaptions: false)
        XCTAssertEqual(frames.width % 2, 0)
        XCTAssertEqual(frames.height % 2, 0)
        let pixels = try image(frames, FilmMoment(time: 0.5)).pixels()
        XCTAssertTrue(stride(from: 3, to: pixels.count, by: 4).allSatisfy { pixels[$0] == 255 })
    }

    func testTheFinishedPictureFadesIntoTheFirstOne() throws {
        let scene = try scene(Answer.slide)
        let frames = try FilmFrames(scene, scale: 1, hasCaptions: false)
        let end = try image(frames, FilmMoment(time: scene.length))
        XCTAssertEqual(try image(frames, FilmMoment(time: 0, finished: 1)).pixels(), end.pixels())
        XCTAssertNotEqual(try image(frames, FilmMoment(time: 0, finished: 0.5)).pixels(), end.pixels())
    }

    func testCaptionsAreOnlyForSilentFilms() throws {
        let scene = try scene(Answer.slide + " \"It comes from the left\"")
        let moment = FilmMoment(time: scene.length / 2)
        let (silent, spoken) = (try FilmFrames(scene, scale: 1, hasCaptions: true), try FilmFrames(scene, scale: 1, hasCaptions: false))
        XCTAssertNotEqual(try image(silent, moment).pixels(), try image(spoken, moment).pixels())
    }

    func testTheHighlighterShows() throws {
        let scene = try scene(Answer.spoken)
        let frames = try FilmFrames(scene, scale: 1, hasCaptions: false)
        let plain = FilmMoment(time: scene.length), marked = FilmMoment(time: scene.length, focus: .init(id: "l", strength: 1))
        XCTAssertNotEqual(try image(frames, plain).pixels(), try image(frames, marked).pixels())
    }

    func testAPictureWithoutASizeIsRefused() throws {
        XCTAssertThrowsError(try FilmFrames(try scene(Answer.slide), scale: 0, hasCaptions: true))
        XCTAssertThrowsError(try FilmFrames(try scene(Answer.slide), scale: 400, hasCaptions: true))
    }
}
