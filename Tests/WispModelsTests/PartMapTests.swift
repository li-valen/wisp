import CoreGraphics
import XCTest
@testable import WispModels

/// What is where in a picture.
final class PartMapTests: XCTestCase {
    private let size = CGSize(width: 400, height: 300), pair = Pair.model, straight = Pair.straight

    func testAClickMeansWhatIsInFront() {
        let middle = CGPoint(x: 200, y: 150)
        XCTAssertEqual(pair.part(at: middle, from: straight, size: size)?.id, "ball", "one looks through glass")
        XCTAssertEqual(pair.part(at: middle, from: Viewpoint(yaw: 180, pitch: 0), size: size)?.id, "box")
        XCTAssertEqual(pair.part(at: middle, from: straight, pose: ModelPose(handles: ["away": 1]), size: size)?.id, "box", "the ball has moved")
        XCTAssertNil(pair.part(at: CGPoint(x: 3, y: 3), from: straight, size: size))
    }

    func testARayIsHitBesideItsLine() {
        let model = Model("Ray", seenFrom: straight, parts: [ModelPart("ray", "light", .ray, [.line([Place(-1, 0, 0), Place(1, 0, 0)])])])
        XCTAssertEqual(model.part(at: CGPoint(x: 200, y: 152), from: straight, size: size)?.id, "ray")
        XCTAssertNil(model.part(at: CGPoint(x: 200, y: 160), from: straight, size: size))
    }

    func testANameStandsBesideTheModel() {
        let place = ModelName.place(for: "ball", spot: CGPoint(x: 200, y: 150), in: size) { self.pair.part(at: $0, from: self.straight, size: self.size) == nil }
        let box = ModelName.frame(of: "ball", at: place)
        XCTAssertTrue(CGRect(origin: .zero, size: size).contains(box))
        XCTAssertNil(pair.part(at: CGPoint(x: box.midX, y: box.midY), from: straight, size: size))
    }
}
