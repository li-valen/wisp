import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// Marks over made-up windows. No window is opened, and the windows of this Mac are never looked at.
@MainActor
class MarkTestCase: XCTestCase {
    static let ring = "@circle 400 300 80 40 \"Share\"\n"
    /// Over the ring, with the pointer beside it.
    let chrome = DeskWindow(number: 7, process: 100, frame: CGRect(x: 0, y: 70, width: 1500, height: 870), title: "Pricing")
    let slack = DeskWindow(number: 8, process: 200, frame: CGRect(x: 100, y: 100, width: 1300, height: 800))

    let clock = ManualClock()
    var displays = TwoDisplays.all
    var time = ContinuousClock.now
    lazy var drawings: Drawings = {
        let drawings = Drawings(displays: { [unowned self] in displays }, pointer: { CGPoint(x: 700, y: 500) })
        drawings.clock = clock
        drawings.frontApp = { 100 }
        drawings.keeper.now = { [unowned self] in time }
        return drawings
    }()
    var keeper: MarkKeeper { drawings.keeper }
    /// How many marks each screen shows for the last answer, whether or not something covers them.
    var counts: [Int] { drawings.screens.map(\.shown.count) }
    /// What can be seen, as labels.
    var seen: [String] {
        MarkWindows.layers(drawings.screens, kept: keeper.kept, hidden: keeper.hidden).filter(\.isInSight).flatMap { $0.screen.shown.compactMap { $0.shown?.0 } }
    }
    var keptLabels: [[String]] { keeper.kept.map { $0.screen.shown.compactMap { $0.shown?.0 } } }

    /// What a question is asked with, and the windows at that moment.
    func pictures(_ desk: [DeskWindow]? = nil) -> [CapturedScreen] {
        TwoDisplays.pictures().map { picture in
            var picture = picture
            picture.desk = desk
            return picture
        }
    }

    func begin(_ desk: [DeskWindow]? = nil) { _ = drawings.begin(question: "Where?", on: pictures(desk), isDrawing: true) }

    func answer(_ text: String, on desk: [DeskWindow]? = nil) {
        begin(desk)
        _ = drawings.words(in: text + "Here it is.") + drawings.finish()
    }

    func note() -> String { keeper.note(on: TwoDisplays.pictures()) ?? "" }
}

extension DeskWindow {
    func moved(by dx: CGFloat) -> DeskWindow { DeskWindow(number: number, process: process, frame: frame.offsetBy(dx: dx, dy: 0), title: title) }
    func away() -> DeskWindow { DeskWindow(number: number, process: process, frame: frame, isOnScreen: false, title: title) }
    func called(_ title: String?) -> DeskWindow { DeskWindow(number: number, process: process, frame: frame, title: title) }
}
