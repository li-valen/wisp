import CoreVideo
@testable import LiveWatch
import LiveWatchCore
import XCTest

final class BufferPictureTests: XCTestCase {
    private let whole = PixelRect(x: 0, y: 0, width: 320, height: 200)

    private func picture(_ buffer: CVPixelBuffer) throws -> BufferPicture {
        try XCTUnwrap(BufferPicture(buffer))
    }

    // MARK: - Gray

    func testGrayIsTheFirstPlaneWithoutTheGapsBetweenItsRows() throws {
        let shade = { (x: Int, y: Int) in Double((x * 3 + y * 7) % 256) }
        let buffer = try MadeUpBuffer.planes(width: 30, height: 20, padding: 99) { x, y in
            MadeUpColor(red: shade(x, y), green: shade(x, y), blue: shade(x, y))
        }
        XCTAssertGreaterThan(CVPixelBufferGetBytesPerRowOfPlane(buffer, 0), 30)
        let expected = GrayImage(width: 30, height: 20, bytes: (0..<20).flatMap { y in (0..<30).map { UInt8(shade($0, y)) } })
        XCTAssertEqual(try picture(buffer).gray, expected)
    }

    func testOtherKindsOfBuffersAreNoPicture() throws {
        XCTAssertNil(BufferPicture(try MadeUpBuffer.packed(color: .white)))
        XCTAssertNil(BufferPicture(try MadeUpBuffer.empty(
            width: 32, height: 20, format: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        )))
    }

    func testAPictureInAnotherFormatCanBeConverted() throws {
        let converted = try BufferPicture.converting(try MadeUpBuffer.packed(color: .brick))
        XCTAssertEqual(converted.gray.bounds, whole)
        XCTAssertEqual(Double(converted.gray[160, 100]), MadeUpColor.brick.luma, accuracy: 2)
        XCTAssertTrue(try Unpacked(converted.jpeg(of: whole, pointer: nil)).shows(.brick, x: 160, y: 100))
    }

    func testAPictureInTheRightFormatIsNotCopied() throws {
        let buffer = try MadeUpBuffer.planes()
        XCTAssertTrue(try BufferPicture.converting(buffer).buffer === buffer)
    }

    // MARK: - The same pixels

    func testTheSamePixelsAreTheSamePictureWhateverIsInTheGaps() throws {
        let old = try picture(MadeUpBuffer.planes(padding: 1) { _, _ in .sea })
        XCTAssertTrue(old.shows(try MadeUpBuffer.planes(padding: 2) { _, _ in .sea }))
    }

    func testOneByteMakesAnotherPictureWhereverTheSearchBegins() throws {
        let old = try picture(MadeUpBuffer.planes())
        for (plane, x, y) in [(0, 0, 0), (0, 319, 199), (0, 7, 120), (1, 0, 0), (1, 319, 99), (1, 8, 50)] {
            let new = try MadeUpBuffer.planes()
            MadeUpBuffer.poke(new, plane: plane, x: x, y: y)
            for row in [0, 119, 120, 121, 199, 200, 5_000, -3] {
                XCTAssertFalse(old.shows(new, lookingFirstAt: row), "plane \(plane), \(x) \(y), from \(row)")
            }
        }
    }

    func testAnotherSizeIsAnotherPicture() throws {
        let old = try picture(MadeUpBuffer.planes())
        XCTAssertFalse(old.shows(try MadeUpBuffer.planes(width: 320, height: 198)))
        XCTAssertFalse(old.shows(try MadeUpBuffer.packed(color: .white)))
    }

    // MARK: - JPEG

    func testTheJPEGHasTheSizeAndColorsOfThePicture() throws {
        for matrix in [kCVImageBufferYCbCrMatrix_ITU_R_709_2, nil] {
            let buffer = try MadeUpBuffer.planes(matrix: matrix) { x, _ in x < 160 ? .brick : .sea }
            let jpeg = try Unpacked(picture(buffer).jpeg(of: whole, pointer: nil))
            XCTAssertEqual([jpeg.width, jpeg.height], [320, 200])
            XCTAssertTrue(jpeg.shows(.brick, x: 40, y: 100), "\(jpeg.color(x: 40, y: 100))")
            XCTAssertTrue(jpeg.shows(.sea, x: 280, y: 100), "\(jpeg.color(x: 280, y: 100))")
        }
    }

    func testAPartIsCutOutPixelByPixel() throws {
        let thing = PixelRect(x: 100, y: 40, width: 60, height: 32)
        let buffer = try MadeUpBuffer.planes { x, y in thing.contains(x: x, y: y) ? .brick : .white }
        let jpeg = try Unpacked(picture(buffer).jpeg(of: PixelRect(x: 90, y: 30, width: 101, height: 77), pointer: nil))
        XCTAssertEqual([jpeg.width, jpeg.height], [101, 77])
        XCTAssertTrue(jpeg.shows(.white, x: 3, y: 3))
        XCTAssertTrue(jpeg.shows(.brick, x: 20, y: 20))
        XCTAssertTrue(jpeg.shows(.white, x: 80, y: 20))
        XCTAssertTrue(jpeg.shows(.white, x: 20, y: 60))
    }

    func testAPartOutsideThePictureIsAnError() throws {
        let picture = try picture(MadeUpBuffer.planes())
        let outside = PixelRect(x: 400, y: 0, width: 10, height: 10)
        for part in [whole.padded(by: 1), outside, PixelRect(x: 5, y: 5, width: 0, height: 5)] {
            XCTAssertThrowsError(try picture.jpeg(of: part, pointer: nil)) { error in
                guard case .failed = error as? LiveFeedError else { return XCTFail("\(error)") }
            }
        }
    }

    // MARK: - The pointer

    func testThePointerIsDrawnWithItsTipAtThatPlace() throws {
        let picture = try picture(MadeUpBuffer.planes())
        let jpeg = try Unpacked(picture.jpeg(of: whole, pointer: CGPoint(x: 100, y: 50)))
        XCTAssertLessThan(jpeg.color(x: 103, y: 60).luma, 90, "inside the arrow")
        XCTAssertTrue(jpeg.shows(.white, x: 100, y: 40), "above the tip")
        XCTAssertTrue(jpeg.shows(.white, x: 92, y: 60), "left of it")
        XCTAssertTrue(jpeg.shows(.white, x: 130, y: 60))
        XCTAssertTrue(jpeg.shows(.white, x: 103, y: 85))
    }

    func testThePointerIsInTheRightPlaceOfAPart() throws {
        let picture = try picture(MadeUpBuffer.planes())
        let part = PixelRect(x: 80, y: 30, width: 100, height: 60)
        let jpeg = try Unpacked(picture.jpeg(of: part, pointer: CGPoint(x: 100, y: 50)))
        XCTAssertLessThan(jpeg.color(x: 23, y: 30).luma, 90)
        XCTAssertTrue(jpeg.shows(.white, x: 60, y: 30))
    }

    func testAPointerElsewhereIsNotDrawn() throws {
        let picture = try picture(MadeUpBuffer.planes())
        let part = PixelRect(x: 80, y: 30, width: 100, height: 60)
        let without = try picture.jpeg(of: part, pointer: nil)
        for pointer in [CGPoint(x: 79, y: 40), CGPoint(x: 180, y: 40), CGPoint(x: 100, y: 29), CGPoint(x: 100, y: 90)] {
            XCTAssertEqual(try picture.jpeg(of: part, pointer: pointer), without)
        }
    }

    func testManyThreadsMayUseOnePicture() async throws {
        let picture = try picture(MadeUpBuffer.planes { _, _ in .sea })
        let whole = whole
        let sizes = try await withThrowingTaskGroup(of: Int.self) { group in
            for _ in 0..<16 {
                group.addTask { try picture.jpeg(of: whole, pointer: CGPoint(x: 9, y: 9)).count + picture.gray.bytes.count }
            }
            return try await group.reduce(into: Set<Int>()) { $0.insert($1) }
        }
        XCTAssertEqual(sizes.count, 1)
    }
}
