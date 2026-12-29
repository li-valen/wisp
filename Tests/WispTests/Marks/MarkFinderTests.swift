import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Where a marked thing is now: among the controls, or else among the words on a new picture.
@MainActor
final class MarkFinderTests: XCTestCase {
    private struct NoAnswer: Error {}

    private let laptop = CGRect(x: 0, y: 0, width: 1600, height: 1000)
    private let monitor = CGRect(x: 1600, y: 200, width: 800, height: 500)
    private var pictures = 0, readings = 0

    private func button(_ name: String, _ frame: CGRect) -> ScreenElement { ScreenElement(id: ElementID(1), kind: .button, name: name, frame: frame) }

    private nonisolated static func line(_ text: String, y: CGFloat) -> [ReadWord] {
        text.split(separator: " ").enumerated().map { ReadWord(String($1), CGRect(x: 100 + CGFloat($0) * 100, y: y, width: 80, height: 20)) }
    }

    private func finder(_ elements: [ScreenElement], failing: Bool = false, words lines: [String] = []) -> MarkFinder {
        MarkFinder(controls: { [unowned self] in
            readings += 1
            if failing { throw NoAnswer() }
            return ElementList(app: nil, elements: elements)
        }, picture: { [unowned self] in
            pictures += 1
            return $0 == monitor || $0 == laptop ? ScreenImage(jpeg: Data([1]), label: "", size: PixelSize(width: 1600, height: 1000)) : nil
        }, reader: { _ in
            ReadPage(size: CGSize(width: 1600, height: 1000), lines: lines.enumerated().map { Self.line($1, y: 100 + CGFloat($0) * 50) })
        }, mainHeight: { 1000 })
    }

    func testAControlIsFoundWithoutAPicture() async {
        let finder = finder([button("Save (4)", CGRect(x: 20, y: 30, width: 80, height: 20)), button("Print", .zero)], words: ["Save it"])
        let place = await finder.place(of: .init(control: NamedControl(.button, "Save (3)"), words: "Save"), on: laptop)
        XCTAssertEqual(place, CGRect(x: 20, y: 950, width: 80, height: 20))
        XCTAssertEqual(pictures, 0)
    }

    func testAControlOnAnotherDisplayIsNotOnThisOne() async {
        let finder = finder([button("Save", CGRect(x: 1700, y: 400, width: 80, height: 20))])
        let thing = MarkFinder.Thing(control: NamedControl(.button, "Save"))
        let (here, there) = (await finder.place(of: thing, on: laptop), await finder.place(of: thing, on: monitor))
        XCTAssertNil(here)
        XCTAssertEqual(there, CGRect(x: 1700, y: 580, width: 80, height: 20))
        XCTAssertEqual(pictures, 0, "It has no words that could be looked for")
    }

    func testWordsAreFoundOnAPictureOfTheirDisplay() async {
        let finder = finder([], words: ["When a tun dries", "it can last, for decades"])
        let place = await finder.place(of: .init(words: "Last for"), on: monitor)
        XCTAssertEqual(place, CGRect(x: 1750, y: 615, width: 90, height: 10), "Half as large there as in the picture")
        XCTAssertEqual(readings, 0, "Nobody asks an app for a control that is not looked for")
    }

    func testWhatIsThereTwiceIsNotFound() async {
        let finder = finder([button("Edit", laptop), button("Edit", laptop)], words: ["Edit this", "and edit that"])
        let place = await finder.place(of: .init(control: NamedControl(.button, "Edit"), words: "Edit"), on: laptop)
        XCTAssertNil(place)
    }

    func testSeveralNeedOneLookAndOnePicture() async {
        let finder = finder([button("Save", CGRect(x: 0, y: 0, width: 80, height: 20))], words: ["one two three"])
        let places = await finder.places(of: [.init(words: "two"), .init(control: NamedControl(.button, "Save")), .init(words: "four"), .init()], on: laptop)
        XCTAssertEqual(places.map { $0?.minX }, [200, 0, nil, nil])
        XCTAssertEqual([readings, pictures], [1, 1])
    }

    func testAnAppThatDoesNotAnswerLeavesTheWords() async {
        let finder = finder([], failing: true, words: ["Save all"])
        let place = await finder.place(of: .init(control: NamedControl(.button, "Save"), words: "Save"), on: laptop)
        XCTAssertEqual(place?.minX, 100)
    }

    func testADisplayThatIsGoneHasNothing() async {
        let place = await finder([], words: ["Save all"]).place(of: .init(words: "Save"), on: CGRect(x: 5, y: 5, width: 5, height: 5))
        XCTAssertNil(place)
    }

    func testTheCameraTakesOnlyThatDisplayAndNoPointer() async throws {
        let small = SyntheticScreen.blank(PixelSize(width: 10, height: 8)), large = SyntheticScreen.blank(PixelSize(width: 20, height: 16))
        var shot = Shot(displayFrame: monitor, hidesWisp: true) { small }
        shot.withoutPointer = { [monitor] in Shot(displayFrame: monitor, hidesWisp: true) { large } }
        let camera = Camera(find: { [laptop, shot] in [Shot(displayFrame: laptop, hidesWisp: true) { throw NoAnswer() }, shot] })
        let picture = try await camera.picture(of: monitor)
        XCTAssertEqual(picture?.size.width, 20)
    }
}
