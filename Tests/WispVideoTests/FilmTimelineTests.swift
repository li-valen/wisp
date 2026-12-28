import WispVisuals
import XCTest
@testable import WispVideo

final class FilmTimelineTests: XCTestCase {
    private let sentences = ["Here is a line with a dot.", "The dot came all the way along it."]

    func testASilentFilmRestsAtBothEnds() throws {
        let order = VideoOrder(try scene(Answer.slide), title: "Dot", framesPerSecond: 60, rest: 1)
        let film = FilmTimeline(order)
        XCTAssertEqual(film.seconds, 1 + 0.9 + 1, accuracy: 0.02)
        XCTAssertTrue(film.moments.prefix(60).allSatisfy { $0.time == 0 })
        XCTAssertTrue(film.moments.suffix(60).allSatisfy { $0.time == order.picture.length })
        XCTAssertEqual(film.moments.map(\.time), film.moments.map(\.time).sorted())
        XCTAssertTrue(film.moments.allSatisfy { $0.finished == 0 && $0.focus == nil })
    }

    func testTheStepWaitsForItsWords() throws {
        let order = VideoOrder(try scene(Answer.spoken), title: "Dot")
        let film = FilmTimeline(order, saying: try narration(sentences))
        let length = order.picture.length
        let start = try XCTUnwrap(film.moments.firstIndex { $0.time < length })
        // The first sentence takes a second, and the finished picture is there until it was said.
        XCTAssertEqual(Double(start) / 60 - FilmTimeline.lead, 1, accuracy: 0.1)
        XCTAssertEqual(film.moments[start].finished, 1, accuracy: 1e-9)
        let end = try XCTUnwrap(film.moments.lastIndex { $0.time < length })
        XCTAssertEqual(Double(end - start) / 60, length, accuracy: 0.05)
        XCTAssertEqual(film.seconds, FilmTimeline.lead + 2 + order.rest, accuracy: 0.1)
        XCTAssertEqual(film.moments.last, FilmMoment(time: length))
    }

    func testTheFinishedPictureLeavesQuickly() throws {
        let film = FilmTimeline(VideoOrder(try scene(Answer.spoken), title: "Dot"), saying: try narration(sentences))
        let fading = film.moments.map(\.finished).filter { $0 > 0 }
        XCTAssertEqual(fading, fading.sorted(by: >))
        XCTAssertEqual(Double(fading.count) / 60, 0.12, accuracy: 0.02)
    }

    func testAMovementLongerThanTheVoiceIsShownToItsEnd() throws {
        let order = VideoOrder(try scene(Answer.slide.replacingOccurrences(of: "slide P -2,-1", with: "slide P -2,-1 slow")), title: "Dot")
        let film = FilmTimeline(order, saying: try narration(["Look."]))
        XCTAssertEqual(film.seconds, FilmTimeline.lead + order.picture.length + order.rest, accuracy: 0.1)
        XCTAssertGreaterThan(order.picture.length, 1)
    }

    func testAPictureThatStaysCanBeSpokenAbout() throws {
        let film = FilmTimeline(VideoOrder(try scene(Answer.still), title: "Dot"), saying: try narration(sentences))
        XCTAssertEqual(film.seconds, FilmTimeline.lead + 2 + 1, accuracy: 0.05)
        XCTAssertEqual(Set(film.moments.map(\.time)), [0])
    }

    func testThePlaneGoesAlongWithTheVoiceToo() throws {
        let picture = try XCTUnwrap(try plane().picture)
        let film = FilmTimeline(VideoOrder(picture, title: "Shear"), saying: try narration(sentences))
        XCTAssertEqual(film.moments.first?.time, picture.length)
        XCTAssertEqual(film.moments.map(\.time).min() ?? 1, 0, accuracy: 0.02)
        XCTAssertEqual(film.moments.last?.time, picture.length)
    }

    func testWhatTheVoicePointsAtIsMarkedWhileItSpeaks() throws {
        let film = FilmTimeline(VideoOrder(try scene(Answer.spoken), title: "Dot"), saying: try narration(sentences))
        let marked = film.moments.indices.filter { film.moments[$0].focus != nil }
        XCTAssertEqual(Set(marked.compactMap { film.moments[$0].focus?.id }), ["l"])
        XCTAssertGreaterThan(Double(try XCTUnwrap(marked.first)) / 60, FilmTimeline.lead + 0.9)
        XCTAssertNil(film.moments.last?.focus)
        // It comes and goes softly.
        XCTAssertLessThan(try XCTUnwrap(film.moments[try XCTUnwrap(marked.first)].focus).strength, 0.3)
        XCTAssertLessThan(try XCTUnwrap(film.moments[try XCTUnwrap(marked.last)].focus).strength, 0.3)
        XCTAssertEqual(marked.compactMap { film.moments[$0].focus?.strength }.max(), 1)
    }
}
