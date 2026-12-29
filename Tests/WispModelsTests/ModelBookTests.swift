import CoreGraphics
import XCTest
@testable import WispModels

final class ModelBookTests: XCTestCase {
    private let size = CGSize(width: 400, height: 300)

    func testTheLineToANameEndsOnWhatCanBeSeenOfItsPart() throws {
        for model in ModelBook.all {
            for part in model.parts where !part.name.isEmpty && !["1", "2", "4", "5"].contains(part.id.suffix(1)) {
                let front = try XCTUnwrap(model.name(of: part.id, from: model.view, size: size), part.id)
                let map = PartMap(model, from: model.view, pose: .rest, size: size, meant: part.id)
                XCTAssertEqual(map.part(at: front.spot)?.id, part.id, "\(model.name) \(front.spot)")
                // Even if it is behind something.
                let back = try XCTUnwrap(model.name(of: part.id, from: Viewpoint(yaw: model.view.yaw + 180, pitch: model.view.pitch), size: size), part.id)
                XCTAssertTrue(CGRect(origin: .zero, size: size).contains(back.spot), "\(model.name) \(part.id) \(back.spot)")
            }
        }
    }

    func testTheModelsStayOnTheirPaperAndAreLightEnough() {
        for model in ModelBook.all {
            XCTAssertLessThan(model.faces, 50_000, model.name)
            XCTAssertEqual(Set(model.parts.map(\.id)).count, model.parts.count, model.name)
            for turn in stride(from: 0.0, to: 360, by: 30) {
                let lens = Lens(model, from: Viewpoint(yaw: turn, pitch: model.view.pitch), size: size)
                let pixels = model.parts.flatMap { part in part.solid.mesh.corners.map { lens.pixel(part.place(in: .rest).point($0.place)) } }
                XCTAssertGreaterThan(pixels.map(\.x).min() ?? -1, 0, "\(model.name) \(turn)")
                XCTAssertLessThan(pixels.map(\.x).max() ?? 9999, Float(size.width), "\(model.name) \(turn)")
                XCTAssertGreaterThan(pixels.map(\.y).min() ?? -1, 0, "\(model.name) \(turn)")
                XCTAssertLessThan(pixels.map(\.y).max() ?? 9999, Float(size.height), "\(model.name) \(turn)")
            }
        }
    }

    /// That is how the lock works: with its key every pin ends where the plug does, and without it none.
    func testTheKeyBringsAllPinsToOneLine() {
        for index in LockShape.pins.indices {
            XCTAssertEqual(LockShape.lift(index, 0).shift.y, 0, accuracy: 0.001, "\(index)")
            XCTAssertLessThan(LockShape.lift(index, 1).shift.y, -0.05)
        }
    }
}
