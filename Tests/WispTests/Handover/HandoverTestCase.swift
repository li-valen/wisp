import AppKit
import WispCore
import XCTest
@testable import Wisp

/// Whole answers without an app around them, on two made-up displays. No window is opened here, and nothing real is looked at.
@MainActor
class HandoverTestCase: XCTestCase {
    static let howTo = "How do I export this?"
    static let twoSteps = """
    @step 1 640 312 "Share"
    Click Share up here.
    @step 2 655 488 "Export"
    Then pick Export.

    """
    nonisolated static let spoken = "Click Share up here. Then pick Export."

    var displays = TwoDisplays.all
    var now = ContinuousClock.now
    var pointer = CGPoint(x: 700, y: 500)
    var place = WorkPlace(app: "Preview", process: 100, window: 7)
    lazy var drawings = Drawings(displays: { [unowned self] in displays }, pointer: { [unowned self] in pointer })
    var handover: Handover { drawings.handover }

    override func setUp() async throws {
        handover.canAct = { true }
        handover.now = { [unowned self] in now }
        handover.place = { [unowned self] in place }
    }

    /// A question goes out as `AppState.respond` sends it. Returns its note, if it hands something over.
    @discardableResult
    func begin(_ question: String, isDrawing: Bool = true, counts: Bool = true) -> String? {
        let note = handover.note(for: question)
        _ = drawings.begin(question: question, on: TwoDisplays.pictures(), isDrawing: isDrawing)
        handover.begin(question, isHandover: note != nil, counts: counts)
        return note
    }

    /// A whole answer, until its voice has ended. Returns what goes in front of the question.
    @discardableResult
    func answer(_ question: String, _ text: String, saying words: String = spoken, isDrawing: Bool = true, counts: Bool = true) -> String? {
        let note = begin(question, isDrawing: isDrawing, counts: counts)
        _ = drawings.words(in: text) + drawings.finish()
        handover.answered(words)
        drawings.voiceEnded()
        return note
    }
}
