import XCTest
@testable import WispCore

final class GuideCourseTests: XCTestCase {
    private let exportTo = ForeseenStep(ends: [.click], kind: "item", name: "Export To", words: "Now Export To.")
    private let pdf = ForeseenStep(ends: [.click], kind: "item", name: "PDF", words: "And PDF.")
    private let next = ForeseenStep(ends: [.click], kind: "button", name: "Next", words: "Click Next.")

    /// A reply as it arrives: lines that Claude writes, and words that are said.
    private enum Part { case line(GuideLine), words(String) }

    private func reply(_ parts: [Part], to course: GuideCourse?, hasMarked: Bool = true) -> GuideCourse? {
        parts.reduce(course?.hearing()) { course, part in
            switch part {
            case let .line(line): GuideCourse.after(line, course)
            case let .words(words): course?.saying(words)
            }
        }?.heardAll(hasMarked: hasMarked)
    }

    private func begun() throws -> GuideCourse {
        try XCTUnwrap(reply([.line(.goal("Export as PDF")), .words("Open the File menu."), .line(.until([.click])), .line(.next(exportTo)), .line(.next(pdf))], to: nil))
    }

    func testAnAnswerMakesAGuide() throws {
        let course = try begun()
        XCTAssertEqual(course.goal, "Export as PDF")
        XCTAssertEqual(course.steps, [GuideStep(number: 1, words: "Open the File menu.", ends: [.click])])
        XCTAssertEqual(course.ahead, [exportTo, pdf])
        XCTAssertFalse(course.isFinished)
    }

    func testAnswersWithoutAGoalMakeNone() {
        XCTAssertNil(reply([.words("It is up here."), .line(.until([.click])), .line(.next(pdf))], to: nil))
    }

    func testTheWordsMayComeBehindTheLine() throws {
        let course = reply([.line(.goal("Export")), .line(.until([.click])), .words("Open the"), .words("File menu.")], to: nil)
        XCTAssertEqual(course?.step, GuideStep(number: 1, words: "Open the File menu.", ends: [.click]))
    }

    func testTheForeseenStepIsTheNextOne() throws {
        let first = try begun(), second = first.goingOn()
        XCTAssertEqual(second.step, GuideStep(number: 2, words: "Now Export To.", ends: [.click], kind: "item", name: "Export To"))
        XCTAssertEqual(second.ahead, [pdf])
        XCTAssertNotEqual(second.turn, first.turn)
        let last = second.goingOn()
        XCTAssertEqual(last.goingOn(), last, "Nothing is known ahead, so it stays where it is")
    }

    func testSeveralStepsAtOnce() throws {
        let course = try begun().goingOn(by: 2)
        XCTAssertEqual(course.steps.map(\.number), [1, 2, 3])
        XCTAssertEqual(course.step?.name, "PDF")
        XCTAssertEqual(try begun().goingOn(by: 3), try begun())
        XCTAssertEqual(try begun().goingOn(by: 0), try begun())
    }

    /// The step at hand stays until a line says how the new one is done: until then the answer may only be a word about this one.
    func testAStepFromALookTakesThePlaceOfWhatWasForeseen() throws {
        let course = try begun(), later = reply([.words("Now click Next."), .line(.until([.gone("Export")])), .line(.next(next))], to: course)
        XCTAssertEqual(later?.steps.count, 2)
        XCTAssertEqual(later?.step, GuideStep(number: 2, words: "Now click Next.", ends: [.gone("Export")]))
        XCTAssertEqual(later?.ahead, [next])
        XCTAssertEqual(course.hearing().saying("Now").turn, course.turn)
    }

    func testAWordAboutTheStepAtHandChangesNothing() throws {
        let course = try begun(), after = try XCTUnwrap(reply([.words("Almost, drag it a bit further.")], to: course, hasMarked: false))
        XCTAssertEqual([after.steps.count, after.turn], [1, course.turn])
        XCTAssertEqual(after.step, course.step)
        XCTAssertEqual(after.ahead, course.ahead)
    }

    /// Claude has forgotten the line. Then only the person can say that it is done.
    func testAMarkWithoutALineIsAStepAllTheSame() throws {
        XCTAssertEqual(reply([.line(.goal("Export")), .words("Open the File menu.")], to: nil)?.step, GuideStep(number: 1, words: "Open the File menu."))
        XCTAssertEqual(try reply([.words("Now this one.")], to: begun())?.step, GuideStep(number: 2, words: "Now this one."))
    }

    func testMoreStepsAheadLeaveTheStepAlone() throws {
        let course = try begun(), more = try XCTUnwrap(reply([.line(.next(next))], to: course, hasMarked: false))
        XCTAssertEqual(more.ahead, [exportTo, pdf, next])
        XCTAssertEqual(more.turn, course.turn)
        XCTAssertEqual(more.goingOn(by: 3).step?.name, "Next")
    }

    func testOnlyTheFirstStepOfAnAnswerCounts() throws {
        let course = reply([.line(.goal("Export")), .words("Open File."), .line(.until([.click])), .words("Then PDF."), .line(.until([.type]))], to: nil)
        XCTAssertEqual(course?.steps.count, 1)
        XCTAssertEqual(course?.step?.ends, [.click])
        XCTAssertEqual(course?.step?.words, "Open File.")
    }

    func testNoMoreThanAFewAreKept() {
        let many = Array(repeating: GuideLine.next(next), count: 20)
        XCTAssertEqual(reply([.line(.goal("A")), .words("One."), .line(.until([.click]))] + many.map(Part.line), to: nil)?.ahead.count, GuideCourse.mostAhead)
    }

    func testBackIsTheStepBefore() throws {
        let first = try begun(), second = first.goingOn(), back = second.goingBack()
        XCTAssertEqual(back.step, first.step)
        XCTAssertEqual(back.ahead, [exportTo, pdf], "The step that they left is the next one again")
        XCTAssertFalse([first.turn, second.turn].contains(back.turn), "What comes back for one of those counts no more")
        XCTAssertEqual(first.goingBack(), first)
    }

    /// Nobody could find a step again that has no name, and what comes after it is no use without it.
    func testBackFromAStepWithoutANameForgetsWhatIsAhead() throws {
        let second = try XCTUnwrap(reply([.words("Now here."), .line(.until([.click])), .line(.next(pdf))], to: begun()))
        XCTAssertEqual(second.goingBack().ahead, [])
        XCTAssertEqual(second.about(kind: "button", name: "Share").goingBack().ahead.map(\.name), ["Share", "PDF"])
    }

    func testTheEnd() throws {
        let course = try XCTUnwrap(reply([.words("That's it."), .line(.finished)], to: begun(), hasMarked: false))
        XCTAssertTrue(course.isFinished)
        XCTAssertEqual(course.steps.count, 1)
        XCTAssertEqual(course.ahead, [])
    }

    func testAnotherGoalIsAnotherGuide() throws {
        let course = try begun()
        XCTAssertEqual(GuideCourse.after(.goal("export as pdf"), course.hearing())?.steps, course.steps, "Claude has only said it again")
        XCTAssertEqual(GuideCourse.after(.goal("Round the corners"), course)?.steps, [])
        XCTAssertNotEqual(GuideCourse.after(.goal("Round the corners"), course)?.turn, course.turn)
        XCTAssertEqual(course.taking(.goal("Something else")), course, "Only the person begins another one")
    }
}
