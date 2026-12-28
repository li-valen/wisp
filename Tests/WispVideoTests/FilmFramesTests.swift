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
        // The paper of a film is up to eight steps of 255 away. Letters may stand a quarter of a pixel elsewhere, see VISUALS.md.
        let inside = CGRect(x: 40, y: 200, width: still.width - 80, height: still.height - 400)
        let pairs = zip(last.pixels(in: inside), still.pixels(in: inside))
        XCTAssertLessThan(pairs.filter { abs(Int($0) - Int($1)) > 8 }.count, 700)
    }

    /// A line, a corner or a second tone would be seen as a stripe in a video.
    func testThePaperHasOneColorToAllFourSides() throws {
        for scale in [1, 1.7] {
            let frames = try FilmFrames(try scene(Answer.still), scale: scale, hasCaptions: true)
            let frame = try image(frames, FilmMoment(time: 0))
            let (right, bottom) = (frame.width - 1, frame.height - 1)
            let places = (0 ... right).flatMap { [($0, 0), ($0, bottom), ($0, bottom - 20)] } + (0 ... bottom).flatMap { [(0, $0), (right, $0), (6, $0)] }
                + (0 ..< 40).flatMap { [($0, $0), (right - $0, bottom - $0), ($0, bottom - $0)] }
            let colors = Set(places.map { frame.color($0.0, $0.1) })
            XCTAssertEqual(colors, [[0xFF, 0xF1, 0xE2]], "at \(scale)")
        }
    }

    func testACaptionStaysOnOneLine() throws {
        let scene = try scene(Answer.slide + " \"It comes all the way from the left side to the right\"")
        let frames = try FilmFrames(scene, scale: 1, hasCaptions: true)
        let (with, without) = (try image(frames, FilmMoment(time: 0)), try image(try FilmFrames(scene, scale: 1, hasCaptions: false), FilmMoment(time: 0)))
        let rows = (0 ..< with.height).filter { y in
            let row = CGRect(x: 0, y: y, width: with.width, height: 1)
            return with.pixels(in: row) != without.pixels(in: row)
        }
        XCTAssertLessThan(rows.count, 22)
        XCTAssertGreaterThan(rows.count, 6)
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
