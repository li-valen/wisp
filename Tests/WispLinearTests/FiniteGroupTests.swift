import XCTest
@testable import WispLinear

final class FiniteGroupTests: XCTestCase {
    private let kinds: [(FiniteGroup.Kind, Int)] = [
        (.cyclic(2), 2), (.cyclic(12), 12), (.cyclic(24), 24), (.dihedral(3), 6), (.dihedral(4), 8), (.dihedral(6), 12), (.symmetric(3), 6), (.symmetric(4), 24),
        (.alternating(3), 3), (.alternating(4), 12), (.quaternion, 8), (.klein, 4), (.product(2, 2), 4), (.product(2, 4), 8),
    ]

    func testEveryGroupIsOne() {
        for (kind, order) in kinds {
            let group = FiniteGroup(kind), all = Set(group.elements)
            XCTAssertEqual(all.count, order, "\(kind)")
            XCTAssertEqual(group.elements.count, order, "\(kind)")
            XCTAssertEqual(group.elements.first, group.identity)
            for a in group.elements { for b in group.elements { XCTAssertTrue(all.contains(a.after(b))) } }
            XCTAssertEqual(Set(group.elements.map(group.name)).count, order, "two elements of \(kind) have one name")
        }
    }

    func testTurnsAndFlipsOfASquare() throws {
        let group = FiniteGroup(.dihedral(4))
        let (r, s) = (try XCTUnwrap(group.element("r")), try XCTUnwrap(group.element("s")))
        XCTAssertEqual(r.after(r).after(r).after(r), group.identity)
        XCTAssertEqual(s.after(s), group.identity)
        XCTAssertEqual(s.after(r).after(s), r.inverse)
        XCTAssertEqual(group.element("r2s"), r.after(r).after(s))
        XCTAssertEqual(group.name(r.after(r).after(r).after(s)), "r^3s")
        // One corner stays where it is.
        XCTAssertEqual(s.images[0], 0)
    }

    func testTheQuaternionsMultiplyAsTheyShould() throws {
        let group = FiniteGroup(.quaternion)
        func product(_ a: String, _ b: String) throws -> String { group.name(try XCTUnwrap(group.element(a)).after(try XCTUnwrap(group.element(b)))) }
        for (a, b, c) in [("i", "j", "k"), ("j", "k", "i"), ("k", "i", "j"), ("j", "i", "-k"), ("i", "i", "-1"), ("-1", "-1", "1"), ("-i", "j", "-k"), ("-i", "-j", "k")] {
            XCTAssertEqual(try product(a, b), c, "\(a) \(b)")
        }
    }

    func testReadsOtherWaysToWriteAGroup() throws {
        for (word, other) in [("z/6", "z6"), ("c6", "z6"), ("k4", "v4"), ("sym3", "s3"), ("dih4", "d4")] {
            XCTAssertEqual(try XCTUnwrap(GroupWord(word), word).group, try XCTUnwrap(GroupWord(other)).group, word)
        }
        let square = FiniteGroup(.dihedral(4))
        XCTAssertEqual(square.element("sr"), square.element("r3s"))
        XCTAssertEqual(try XCTUnwrap(GroupWord("s4/d4")).subgroup?.count, 8)
    }

    /// Cosets cover everything once, and all of them are as large as the subgroup.
    func testCosetsCutTheGroupIntoEqualPieces() throws {
        for word in ["z12/4", "z24/6", "d4/r2", "d4/s", "s\\d4", "d6/r3,s", "s3/(1,2)", "(1,2)\\s3", "s4/v4", "s4/a4", "s4/s3", "a4/v4", "s4/(1,2,3,4)", "s4/d4", "d4/sr", "z/12/4", "q8/i", "q8/-1", "v4/a"] {
            let picture = try XCTUnwrap(GroupWord(word), word)
            let subgroup = try XCTUnwrap(picture.subgroup, word)
            let cosets = picture.cosets
            XCTAssertEqual(cosets.flatMap(\.elements).count, picture.group.elements.count, word)
            XCTAssertEqual(Set(cosets.flatMap(\.elements)), Set(picture.group.elements), word)
            XCTAssertTrue(cosets.allSatisfy { $0.elements.count == subgroup.count }, word)
            XCTAssertEqual(cosets[0].elements, subgroup, word)
            for coset in cosets {
                for (index, element) in coset.elements.enumerated() {
                    let product = picture.isRight ? subgroup[index].after(coset.leader) : coset.leader.after(subgroup[index])
                    XCTAssertEqual(element, product, word)
                }
            }
        }
    }

    /// The colors are those of the left cosets on both sides, so a row of one color on the right means that nothing changes.
    func testRowsOfTheRightAreOfOneColorWhenTheSubgroupIsNormal() throws {
        func isPlain(_ word: String) throws -> Bool {
            let picture = try XCTUnwrap(GroupWord(word), word)
            return picture.cosets.allSatisfy { Set($0.elements.map(picture.color)).count == 1 }
        }
        for word in ["r2\\d4", "r\\d4", "v4\\s4", "a4\\s4", "(1,2,3)\\s3", "z12/3"] { XCTAssertTrue(try isPlain(word), word) }
        for word in ["s\\d4", "(1,2)\\s3", "s3\\s4", "(1,2)(3,4)\\s4"] { XCTAssertFalse(try isPlain(word), word) }
    }

    func testClassesOfTheSymmetricGroupAreItsCycleTypes() throws {
        XCTAssertEqual(FiniteGroup(.symmetric(4)).classes.map(\.count).sorted(), [1, 3, 6, 6, 8])
        XCTAssertEqual(FiniteGroup(.alternating(4)).classes.map(\.count).sorted(), [1, 3, 4, 4])
        XCTAssertEqual(FiniteGroup(.dihedral(4)).classes.map(\.count).sorted(), [1, 1, 2, 2, 2])
    }

    func testReadsNothingElse() {
        for word in ["house", "d", "d2", "d9", "z1", "z99", "s5", "a5", "s", "star", "d4/x", "d4/", "/d4", "z12/x", "s3/(1,9)", "z12/", "d4/r/s", "sun", "z"] {
            XCTAssertNil(GroupWord(word), word)
        }
    }

    /// The corner that was at place i is drawn where the permutation says.
    func testAPictureOfASymmetryIsThatSymmetry() {
        for count in 3 ... 6 {
            let group = FiniteGroup(.dihedral(count))
            for element in group.elements {
                let pose = PolygonPose(element, count: count)
                for corner in 0 ..< count {
                    let (is_, should) = (pose.place(of: corner, at: 1), PolygonPose.home(element.images[corner], count: count))
                    XCTAssertEqual(is_.x, should.x, accuracy: 1e-9)
                    XCTAssertEqual(is_.y, should.y, accuracy: 1e-9)
                    XCTAssertEqual(pose.place(of: corner, at: 0).x, PolygonPose.home(corner, count: count).x, accuracy: 1e-9)
                }
            }
        }
    }
}
