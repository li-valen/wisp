import CoreGraphics
import LiveWatchCore
import LiveWatchFakes
import WispHandsCore
import XCTest

/// Whatever is sent, a pixel Claude names has to be the spot on the desktop that this pixel shows.
final class SendGateMappingTests: XCTestCase {
    /// Every scale and side of the main screen: uneven, 3 points to a pixel, upright, one to one, negative origins.
    private let desk = [
        LiveDisplay(id: 11, pixelWidth: 798, pixelHeight: 518, frame: CGRect(x: 0, y: 0, width: 1512, height: 982)),
        LiveDisplay(id: 12, pixelWidth: 640, pixelHeight: 360, frame: CGRect(x: -1920, y: -300, width: 1920, height: 1080)),
        LiveDisplay(id: 13, pixelWidth: 800, pixelHeight: 450, frame: CGRect(x: 200, y: -1440, width: 2560, height: 1440)),
        LiveDisplay(id: 14, pixelWidth: 449, pixelHeight: 798, frame: CGRect(x: 1512, y: 0, width: 1080, height: 1920)),
        LiveDisplay(id: 15, pixelWidth: 640, pixelHeight: 400, frame: CGRect(x: -1000, y: 780, width: 640, height: 400)),
    ]
    private let clock = VirtualClock()

    /// Changes things at random for some turns, and after each of them puts together what Claude has, only from the pictures
    /// and their `ScreenFrame`s. It has to be the desktop.
    func testClaudesPicturesPutTogetherAreAlwaysTheDesktop() async throws {
        var random = SendGateScene.Numbers(seed: 42)
        let feed = FakeFeed(displays: desk)
        let gate = SendGate(frames: feed, comparing: SimpleComparing(), memory: .kept, clock: clock) {
            CGPoint(x: -500, y: 900)
        }
        var shown = Dictionary(uniqueKeysWithValues: desk.map { display in
            (display.id, GrayImage.speckled(width: display.pixelWidth, height: display.pixelHeight, seed: Int(display.id)))
        })
        var claude = shown.mapValues { [UInt8](repeating: 0, count: $0.bytes.count) }
        var kinds = (parts: 0, whole: 0)
        for turn in 0..<9 {
            for display in desk {
                guard let gray = shown[display.id] else { continue }
                let new = turn == 0 ? gray : changed(gray, using: &random)
                shown[display.id] = new
                feed.show(new, on: display, at: clock.now)
            }
            let pictures = try await gate.turn(of: nil)
            for picture in pictures {
                try look(at: picture, on: shown, adding: &claude)
                let isPart = picture.label.contains("only the part")
                kinds = isPart ? (kinds.parts + 1, kinds.whole) : (kinds.parts, kinds.whole + 1)
            }
            for (id, gray) in shown { XCTAssertTrue(claude[id] == gray.bytes, "turn \(turn), display \(id)") }
        }
        XCTAssertGreaterThan(kinds.parts, 5)
        XCTAssertGreaterThan(kinds.whole, 10)
    }

    /// The pixel's place on the desktop, looked up without any code of LiveWatch, has to be the pixel that the JPEG shows.
    private func look(
        at picture: HandsPicture, on shown: [CGDirectDisplayID: GrayImage], adding claude: inout [CGDirectDisplayID: [UInt8]]
    ) throws {
        let drawn = try XCTUnwrap(SendGateScene.DrawnPart(picture))
        XCTAssertEqual(drawn.part.width, picture.screen.pixelWidth, "one pixel of the screen to one of the picture")
        XCTAssertEqual(drawn.part.height, picture.screen.pixelHeight)
        let middle = CGPoint(x: picture.screen.frame.midX, y: picture.screen.frame.midY)
        let display = try XCTUnwrap(desk.first { $0.frame.contains(middle) })
        let gray = try XCTUnwrap(shown[display.id])
        guard gray.bounds.contains(drawn.part) else { return XCTFail("a part outside its picture: \(drawn.part)") }
        var seen = try XCTUnwrap(claude[display.id])
        var wrong = 0
        for y in 0..<drawn.part.height {
            for x in 0..<drawn.part.width {
                let pixel = PicturePixel(x: Double(x), y: Double(y), screen: picture.screen.number)
                guard let point = picture.screen.point(of: pixel), display.frame.contains(point) else {
                    wrong += 1
                    continue
                }
                let across = Int((point.x - display.frame.minX) / display.frame.width * Double(display.pixelWidth))
                let down = Int((point.y - display.frame.minY) / display.frame.height * Double(display.pixelHeight))
                if across != drawn.part.x + x || down != drawn.part.y + y { wrong += 1 }
                seen[down * display.pixelWidth + across] = gray.bytes[(drawn.part.y + y) * gray.width + drawn.part.x + x]
            }
        }
        XCTAssertEqual(wrong, 0, "pixels that lead to another place, screen \(picture.screen.number)")
        claude[display.id] = seen
    }

    /// Nothing, one spot, or two, anywhere, the edges included.
    private func changed(_ gray: GrayImage, using random: inout SendGateScene.Numbers) -> GrayImage {
        (0..<Int.random(in: 0...2, using: &random)).reduce(gray) { gray, _ in
            let width = Int.random(in: 1...160, using: &random)
            let height = Int.random(in: 1...120, using: &random)
            let x = Int.random(in: 0...(gray.width - width), using: &random)
            let y = Int.random(in: 0...(gray.height - height), using: &random)
            var bytes = gray.bytes
            for row in y..<(y + height) {
                for column in x..<(x + width) { bytes[row * gray.width + column] ^= 0x80 }
            }
            return GrayImage(width: gray.width, height: gray.height, bytes: bytes) ?? gray
        }
    }

    /// What TargetTrack goes by: the same pixel in `SentPicture` as in the picture itself, on every display.
    func testWhatTheGateRemembersHasTheSamePixels() async throws {
        for display in desk {
            let feed = FakeFeed(displays: [display])
            let gate = SendGate(frames: feed, comparing: SimpleComparing(), memory: .kept, clock: clock) { .zero }
            let first = GrayImage.speckled(width: display.pixelWidth, height: display.pixelHeight)
            await gate.begin(with: [feed.show(first, on: display, at: clock.now)], pointer: .zero)
            let spot = PixelRect(x: display.pixelWidth - 90, y: 210, width: 30, height: 30)
            let second = first.painting(spot, shade: 128)
            feed.show(second, on: display, at: clock.now)
            let pictures = try await gate.turn(of: 1)
            XCTAssertEqual(pictures.map(\.screen.number), [2])
            let loaded = await gate.picture(number: 2)
            let known = try XCTUnwrap(loaded)
            XCTAssertEqual(known.gray, second.cropped(to: known.part))
            for (x, y) in [(0, 0), (known.part.width - 1, known.part.height - 1), (100, 50)] {
                let onPart = try XCTUnwrap(known.screen.point(of: PicturePixel(x: Double(x), y: Double(y), screen: 2)))
                let onWhole = display.numbered(1).pixel(of: onPart)
                XCTAssertEqual(onWhole, PicturePixel(x: Double(known.part.x + x), y: Double(known.part.y + y)))
            }
            XCTAssertNil(known.screen.point(of: PicturePixel(x: Double(known.part.width), y: 0, screen: 2)))
        }
    }

    func testThePointerIsDrawnWhereItIsOnEachDisplay() async throws {
        for display in desk {
            let spot = PicturePixel(x: 123, y: 87, screen: 1)
            let place = try XCTUnwrap(display.numbered(1).point(of: spot))
            let gray = GrayImage.plain(width: display.pixelWidth, height: display.pixelHeight)
            let feed = FakeFeed(displays: [display])
            feed.show(gray, on: display, at: clock.now)
            let gate = SendGate(frames: feed, comparing: SimpleComparing(), memory: .kept, clock: clock) { place }
            let pictures = try await gate.turn(of: nil)
            XCTAssertEqual(pictures.compactMap { SendGateScene.DrawnPart($0) }.map(\.pointer), ["123,87"])
        }
    }
}
