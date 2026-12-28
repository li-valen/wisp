import XCTest
@testable import WispVisuals

final class ReelTests: XCTestCase {
    private func place(_ reel: Reel, _ id: String, at time: Double = .infinity) -> Spot? { reel.frame(at: time).figure(id)?.form.place }

    private func number(_ reel: Reel, _ id: String, at time: Double = .infinity) -> Double? {
        guard case let .number(value)? = reel.frame(at: time).figure(id)?.form else { return nil }
        return value
    }

    /// The promise that everything else rests on: whatever the steps are, a play ends on the picture that was there before.
    func testEveryPlayEndsOnTheStillPicture() throws {
        let things = """
        @board grid "Any" -4..4 -4..4
        @put h 0.5 "h"
        @put n 3 "n"
        @put f h*x^2
        @put P 1,f(1) "P"
        @put u arrow 1,2
        @put l line P u
        @put s polygon 0,0 1,0 1,1
        @put b blob 0,0 2,0 2,2 0,2
        @put o circle P h
        @put c cos(t),sin(t)
        @put T matrix h,1 0,1
        @put S matrix 0,-1 1,0
        """
        let still = try reel(things).still
        let steps = [
            "run h 3", "run h -1", "run n 9", "trace f c", "show P l", "slide P 0,0", "slide u -1,-1", "turn s b 120", "turn u 90 0,0", "flip s 0,0 1,2", "flip b u",
            "apply T", "apply S", "morph s b", "morph b o", "trace s with", "turn s 45 fast", "slide s 3,3 slow",
        ]
        var random = SeededRandom(seed: 11)
        for _ in 0 ..< 200 {
            let some = (0 ..< Int.random(in: 1 ... 6, using: &random)).compactMap { _ in steps.randomElement(using: &random) }
            let reel = try reel(things + "\n" + some.map { "@move " + $0 }.joined(separator: "\n"))
            XCTAssertEqual(reel.beats.count, some.count)
            XCTAssertLessThanOrEqual(reel.length, StageLimits.seconds + 1e-9)
            for end in [reel.length, .infinity] { XCTAssertEqual(looks(reel.frame(at: end)), looks(still), "\(some)") }
        }
    }

    /// Everything that can be seen of a frame. Where a curve keeps its numbers is not part of it.
    private func looks(_ frame: StageFrame) -> [String] {
        frame.figures.map { figure in
            let form: String
            switch figure.form {
            case let .graph(graph): form = "\(graph.heights(at: [-2, -1, 0.3, 1, 2])) \(graph.placement)"
            case let .trail(trail): form = "\(trail.spots(at: [0, 1, 2]))"
            default: form = "\(figure.form)"
            }
            return "\(figure.id) \(form) \(figure.label) \(figure.tint) \(figure.isDashed) \(figure.reach) \(figure.presence) \(figure.decimals)"
        }
    }

    /// What is not among the movers is painted only once, so it must really never change.
    func testOnlyTheMoversChange() throws {
        let things = "@board grid \"M\" -4..4 -4..4\n@put h 1\n@put f h*x\n@put P 1,f(1)\n@put Q 2,2\n@put l line P Q\n@put m line Q 0,0\n@put u arrow 1,1\n@put T matrix 2,0 0,1\n@put w arrow T(u)"
        for (step, movers) in [("run h 2", Set(["h", "f", "P", "l"])), ("slide Q 0,0", ["Q", "l", "m"]), ("trace l", ["l"]), ("turn u 90", ["u", "w"]), ("apply T", ["f", "P", "Q", "l", "m", "u", "T"])] {
            let reel = try reel(things + "\n@move " + step)
            XCTAssertEqual(reel.movers, movers, step)
            for part in stride(from: 0.0, through: 1, by: 0.1) {
                for figure in reel.frame(at: part * reel.length).figures where !reel.movers.contains(figure.id) {
                    XCTAssertEqual(figure, reel.still.figure(figure.id), "\(step): \(figure.id)")
                }
            }
        }
    }

    func testANumberTakesEverythingAlong() throws {
        let reel = try reel("@board plot \"Limit\" 0..3 0..9\n@put f x^2\n@put h 0.1\n@put Q 1+h,f(1+h)\n@put m (f(1+h)-f(1))/h \"slope\"\n@put g f'(x)\n@move run h 2")
        XCTAssertEqual(number(reel, "h", at: 0), 2)
        assertEqual(place(reel, "Q", at: 0), Spot(3, 9))
        XCTAssertEqual(number(reel, "m", at: 0) ?? 0, 4, accuracy: 1e-12)
        XCTAssertEqual(number(reel, "m") ?? 0, 2.1, accuracy: 1e-12)
        guard case let .graph(slope)? = reel.still.figure("g")?.form else { return XCTFail("no graph") }
        XCTAssertEqual(slope.height(at: 1.5), 3, accuracy: 1e-12)
        XCTAssertEqual(reel.frame(at: 0).figure("m")?.decimals, 2)
        XCTAssertEqual(reel.still.figure("m")?.decimals, 1, "2.1")
    }

    func testCountersStayWhole() throws {
        let reel = try reel("@board plot \"Count\" 0..1 0..1\n@put n 8 \"n\"\n@put a 2 \"a\"\n@put s sum(k,1,n,1)\n@move run n 1\n@move run a 1 with")
        for part in stride(from: 0.0, through: 1, by: 0.05) {
            let count = try XCTUnwrap(number(reel, "n", at: part * reel.length))
            XCTAssertEqual(count, count.rounded())
            XCTAssertEqual(number(reel, "s", at: part * reel.length), count)
        }
        XCTAssertEqual(reel.still.figure("n")?.decimals, 0)
        XCTAssertEqual(reel.frame(at: 0.1).figure("a")?.decimals, 2)
        XCTAssertEqual(reel.still.figure("a")?.decimals, 0)
        XCTAssertNotEqual(number(reel, "a", at: reel.length * 0.4), number(reel, "a", at: reel.length * 0.4)?.rounded())
    }

    func testTurnsAroundTheMiddleAndBackwardsInOrder() throws {
        let reel = try reel("""
        @board sketch "Square" -3..3 -3..3
        @put s polygon 2,2 1,2 1,1 2,1
        @put A 2,2
        @move turn s A 90
        @move flip s A 0,0 1,1
        """)
        // Before the flip over the diagonal A is where it is, since it lies on it. A quarter turn before that it was at 2,1.
        assertEqual(place(reel, "A", at: 0), Spot(2, 1))
        assertEqual(place(reel, "A", at: reel.beats[0].end), Spot(2, 2))
        guard case let .polygon(start)? = reel.frame(at: 0).figure("s")?.form else { return XCTFail("no square") }
        for (corner, expected) in zip(start, [Spot(2, 1), Spot(2, 2), Spot(1, 2), Spot(1, 1)].map { Spot($0.x, $0.y) }) { XCTAssertEqual(corner.distance(to: Spot(1.5, 1.5)), expected.distance(to: Spot(1.5, 1.5)), accuracy: 1e-9) }
    }

    func testAMatrixCarriesWhatWasThereBefore() throws {
        let reel = try reel("@board grid \"Map\" -4..4 -4..4\n@put u arrow 1,2\n@put T matrix 1,1 0,1\n@put w arrow T(u)\n@put d det(T) \"det\"\n@move apply T")
        assertEqual(place(reel, "u", at: 0), Spot(1, 2))
        assertEqual(place(reel, "u"), Spot(3, 2))
        assertEqual(place(reel, "w", at: 0), Spot(3, 2), "what comes after the matrix stays")
        assertEqual(reel.still.figure("u")?.before?.place, Spot(1, 2))
        XCTAssertNil(reel.still.figure("w")?.before)
        XCTAssertEqual(number(reel, "d"), 1)
    }

    func testTwoMatricesFollowEachOther() throws {
        let reel = try reel("@board grid \"Two\" -4..4 -4..4\n@put u arrow 1,0\n@put A matrix 0,-1 1,0\n@put B matrix 2,0 0,1\n@move apply A\n@move apply B")
        assertEqual(place(reel, "u", at: reel.beats[0].end), Spot(0, 1))
        assertEqual(place(reel, "u"), Spot(0, 1), "B(A(u)), and A comes first")
        XCTAssertEqual(reel.still.figures.filter { if case .grid = $0.form { return true } else { return false } }.map(\.id), ["B"])
        XCTAssertEqual(reel.still.figure("B")?.form, .grid(LinearMap(0, -2, 1, 0)))
    }

    func testVectorsAddUp() throws {
        let reel = try reel("@board grid \"Sum\" -4..4 -4..4\n@put u arrow 2,1\n@put v arrow -1,2\n@put a 2\n@put w arrow a*u-v/2\n@put s u+v\n@put l len(u)\n@put d dot(u,v)\n@put e1 det(u,v)\n@put T matrix 0,-1 1,0\n@put p T(1,0)+(2,3)\n@put q T((0,a))")
        assertEqual(place(reel, "p"), Spot(2, 4))
        assertEqual(place(reel, "q"), Spot(-2, 0))
        XCTAssertEqual(reel.still.figure("w")?.before, .arrow(from: .origin, to: Spot(4.5, 1)))
        XCTAssertEqual(reel.still.figure("s")?.before, .dot(Spot(1, 3)))
        XCTAssertEqual(number(reel, "l") ?? 0, 5.0.squareRoot(), accuracy: 1e-12)
        XCTAssertEqual([number(reel, "d"), number(reel, "e1")], [0, 5])
    }

    func testAPlaceOnAPathAndItsVelocity() throws {
        let reel = try reel("@board grid \"Path\" -4..4 -4..4\n@put c 2cos(t),sin(t)\n@put a pi/2\n@put P c(a)\n@put v arrow P P+c'(a)")
        assertEqual(place(reel, "P"), Spot(0, 1))
        assertEqual(place(reel, "v"), Spot(-2, 1))
    }

    func testOneShapeGrowsOutOfAnother() throws {
        let reel = try reel("@board sketch \"Same\" -2..2 -2..2\n@put q polygon 1,1 -1,1 -1,-1 1,-1\n@put o circle 0,0 1\n@move morph o q")
        guard case let .outline(start, true)? = reel.frame(at: 0).figure("o")?.form else { return XCTFail("no outline") }
        for spot in start { XCTAssertEqual(max(abs(spot.x), abs(spot.y)), 1, accuracy: 0.05) }
        let sizes = stride(from: 0.0, through: 0.99, by: 0.1).compactMap { part -> Double? in
            guard case let .outline(spots, _)? = reel.frame(at: part * reel.length).figure("o")?.form else { return nil }
            return spots.map(\.length).min()
        }
        XCTAssertTrue(sizes.allSatisfy { $0 > 0.95 }, "it must not cave in on the way")
    }

    func testSaysWhatCannotBeDrawnAndDrawsTheRest() throws {
        let stage = try stage("@board plot \"Broken\" 0..1 0..1\n@put a b+1\n@put b a+1\n@put f g(x)\n@put c x\n@put P f(1)\n@put q 1/0\n@move run f 2\n@move trace nobody\n@move trace c")
        let reel = Reel(stage)
        XCTAssertEqual(Set(reel.problems.map(\.id)), ["a", "b", "f", "P", "q", "@move run f 2", "@move trace nobody"])
        XCTAssertNil(reel.still.figure("q"), "nothing is written next to a number that has no value")
        XCTAssertTrue(reel.problems.allSatisfy { !$0.reason.isEmpty })
        XCTAssertEqual(reel.beats.map(\.index), [2])
        XCTAssertNotNil(reel.still.figure("c"))
        XCTAssertTrue(StageText.note(for: stage, problems: reel.problems).contains("Not drawn, because"))
    }

    func testAFunctionNeverSeesTheNamesAroundItsCall() throws {
        let reel = try reel("@board plot \"Scopes\" 0..1 0..1\n@put f sum(k,1,3,x*k)\n@put g sum(k,1,2,f(k))\n@put t 4\n@put P t,2t")
        XCTAssertEqual(number(reel, "g"), 18, "f(1) + f(2) = 6 + 12")
        assertEqual(place(reel, "P"), Spot(4, 8))
    }

    func testFindsAViewThatHoldsTheWholePlay() throws {
        let stage = try stage("@board plot \"Fit\"\n@put h 0.1\n@put f x^2 0..2\n@put Q 1+h,f(1+h)\n@move run h 3")
        let view = try XCTUnwrap(stage.view)
        XCTAssertTrue(view.x.contains(4) && view.y.contains(16) && view.x.contains(0))
        let wild = try XCTUnwrap(try self.view("@board plot \"Wild\"\n@put f 1/x"))
        XCTAssertLessThan(wild.y.upperBound, 20)
        XCTAssertNotNil(try self.view("@board sketch \"Dot\"\n@put P 5,5"))
    }

    private func view(_ answer: String) throws -> StageView? { try stage(answer).view }
}
