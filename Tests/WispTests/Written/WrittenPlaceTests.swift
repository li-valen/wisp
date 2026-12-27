import XCTest
@testable import Wisp

/// Where a written slip lies beside the ember: always on the screen, and never on what is being shown.
@MainActor
final class WrittenPlaceTests: XCTestCase {
    private static let sizes = [CGSize(width: 90, height: 26), CGSize(width: 240, height: 76), CGSize(width: 236, height: 90)]
    private static let labels = ["OK", "The button that exports the whole document with all its pages as one PDF file"]

    private func frame(_ written: WrittenPlace, _ size: CGSize, around center: CGPoint) -> CGRect {
        let offset = written.spot(for: size).offset
        let middle = CGPoint(x: center.x + offset.width, y: center.y - offset.height)
        return CGRect(x: middle.x - size.width / 2, y: middle.y - size.height / 2, width: size.width, height: size.height)
    }

    /// Every place that a companion can point at, on every display, edges and corners included.
    private func forEveryTarget(_ check: (CGPoint, Display) -> Void) {
        for display in TwoDisplays.all {
            for x in stride(from: display.frame.minX + 1, to: display.frame.maxX, by: 47) {
                for y in stride(from: display.frame.minY + 1, to: display.frame.maxY, by: 41) { check(CGPoint(x: x, y: y), display) }
            }
        }
    }

    func testWhilePointingItKeepsOffTheLabelTheTargetAndTheEdges() {
        forEveryTarget { target, display in
            for label in Self.labels {
                let perch = Perch(target: target, label: label, screen: display.frame)
                let place = WrittenPlace(beside: perch, saying: nil, pointer: CGPoint(x: -9000, y: -9000), in: display.frame)
                for size in Self.sizes {
                    let slip = frame(place, size, around: perch.center)
                    XCTAssertTrue(display.frame.contains(slip), "\(label) at \(target): \(slip)")
                    XCTAssertFalse(slip.intersects(SlipPlacement.label(of: perch)), "\(label) at \(target): \(slip)")
                    XCTAssertFalse(slip.intersects(CGRect(x: target.x - 30, y: target.y - 8, width: 60, height: 16)), "It hides \(target): \(slip)")
                    XCTAssertFalse(slip.intersects(CGRect(x: perch.center.x - 9, y: perch.center.y - 12, width: 18, height: 24)), "It hides the ember")
                }
            }
        }
    }

    func testInTheMiddleOfAScreenItIsOnTheOtherSideOfTheLabel() {
        let perch = Perch(target: CGPoint(x: 700, y: 500), label: "Save", screen: TwoDisplays.laptop.frame)
        XCTAssertEqual(perch.placement.side, .right)
        let slip = frame(WrittenPlace(beside: perch, saying: nil, pointer: .zero, in: TwoDisplays.laptop.frame), Self.sizes[1], around: perch.center)
        XCTAssertLessThanOrEqual(slip.maxX, perch.center.x - CompanionMetrics.bubbleGap)
    }

    func testBesideThePointerItHidesNeitherThePointerNorItsLine() {
        forEveryTarget { pointer, display in
            let home = CompanionMotion.home(beside: pointer, in: display.frame)
            for size in Self.sizes {
                let slip = frame(WrittenPlace(following: home, saying: nil, pointer: pointer, in: display.frame), size, around: home)
                XCTAssertTrue(display.frame.contains(slip), "\(pointer): \(slip)")
                XCTAssertFalse(slip.insetBy(dx: -4, dy: -4).contains(pointer), "\(pointer): \(slip)")
            }
        }
    }

    /// "Press Esc twice to stop me." hangs there as well.
    func testItKeepsOffANotice() {
        forEveryTarget { pointer, display in
            let home = CompanionMotion.home(beside: pointer, in: display.frame)
            let placement = BubblePlacement(beside: home, in: display.frame)
            for words in Self.labels {
                let notice = SlipPlacement.label(words, at: placement, beside: home)
                let place = WrittenPlace(following: home, saying: words, pointer: pointer, in: display.frame)
                for size in Self.sizes {
                    let slip = frame(place, size, around: home)
                    XCTAssertFalse(slip.intersects(notice), "\(words) at \(pointer)")
                    XCTAssertTrue(display.frame.contains(slip), "\(words) at \(pointer)")
                }
            }
        }
    }

    func testItKeepsOffWhatWasCircledIfThereIsAnotherPlace() {
        let (home, size) = (CGPoint(x: 700, y: 500), Self.sizes[1])
        let circled = CGRect(x: 740, y: 440, width: 200, height: 60)
        let place = WrittenPlace(following: home, saying: nil, pointer: CGPoint(x: 674, y: 526), in: TwoDisplays.laptop.frame, on: WrittenGround(marks: [circled]))
        XCTAssertFalse(frame(place, size, around: home).intersects(circled))
    }

    /// The next sentence comes where the last one was, and nothing hops while the pointer moves a little.
    func testItStaysOnItsSideAsLongAsItCan() {
        let (display, size) = (TwoDisplays.laptop, Self.sizes[1])
        var (last, changes): (WrittenPlace.Spot?, Int) = (nil, 0)
        for x in (0 ..< 40).map({ 1180.0 + Double($0) }) + (0 ..< 40).map({ 1220.0 - Double($0) }) {
            let pointer = CGPoint(x: x, y: 500)
            let home = CompanionMotion.home(beside: pointer, in: display.frame)
            let spot = WrittenPlace(following: home, saying: nil, pointer: pointer, in: display.frame, keeping: last).spot(for: size)
            if let last, last.side != spot.side { changes += 1 }
            last = spot
        }
        XCTAssertLessThanOrEqual(changes, 1)
    }

    /// A sentence of one line lies level with the ember. The long one after it hangs down as ever, and not up over the line of the pointer.
    func testALongSentenceAfterAShortOneLiesWhereItAlwaysDoes() {
        forEveryTarget { pointer, display in
            let home = CompanionMotion.home(beside: pointer, in: display.frame)
            func spot(_ size: CGSize, after last: WrittenPlace.Spot?) -> WrittenPlace.Spot {
                WrittenPlace(following: home, saying: nil, pointer: pointer, in: display.frame, keeping: last).spot(for: size)
            }
            XCTAssertEqual(spot(Self.sizes[2], after: spot(Self.sizes[0], after: nil)), spot(Self.sizes[2], after: nil), "\(pointer)")
        }
    }

    /// The view that the companion is drawn in has an end, and nothing beyond it can be seen.
    func testEverySlipFitsOnTheStage() {
        let half = CGSize(width: CompanionMetrics.stageSize.width / 2, height: CompanionMetrics.stageSize.height / 2)
        forEveryTarget { target, display in
            for label in Self.labels {
                let perch = Perch(target: target, label: label, screen: display.frame)
                let place = WrittenPlace(beside: perch, saying: nil, pointer: target, in: display.frame)
                for size in Self.sizes {
                    let offset = place.spot(for: size).offset
                    XCTAssertLessThanOrEqual(abs(offset.width) + size.width / 2 + 5, half.width, "\(label) at \(target)")
                    XCTAssertLessThanOrEqual(abs(offset.height) + size.height / 2 + 5, half.height, "\(label) at \(target)")
                }
            }
        }
    }
}
