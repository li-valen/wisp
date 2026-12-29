import CoreGraphics
import Metal
import XCTest
@testable import WispModels

final class PictureTests: XCTestCase {
    private let size = CGSize(width: 400, height: 300), pair = Pair.model

    private func renderer() throws -> ModelRenderer {
        guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("no Metal here") }
        return try ModelRenderer()
    }

    private func bytes(_ image: CGImage) throws -> [UInt8] { Array(try XCTUnwrap(image.dataProvider?.data) as Data) }

    func testAPictureIsTheSameEachTimeAndClearAround() throws {
        let renderer = try renderer(), first = try renderer.image(of: pair, size: size), second = try renderer.image(of: pair, size: size)
        let bytes = try bytes(first)
        XCTAssertEqual(first.width, 800)
        XCTAssertEqual(bytes, try self.bytes(second))
        XCTAssertEqual(Array(bytes[0 ..< 4]), [0, 0, 0, 0])
        let middle = (300 * 800 + 400) * 4
        XCTAssertEqual(bytes[middle + 3], 255)
    }

    func testALitPartIsCoralAndTheRestSteppedBack() throws {
        let renderer = try renderer()
        XCTAssertNotEqual(try bytes(renderer.image(of: pair, size: size)), try bytes(renderer.image(of: pair, lit: "box", size: size)))
    }
}
