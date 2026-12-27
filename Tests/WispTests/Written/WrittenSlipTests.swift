import SwiftUI
import XCTest
@testable import Wisp

/// The owner's first two rules, for the slips with sentences: cream paper on every Mac, and nothing changes its shape. The window here is
/// never shown.
@MainActor
final class WrittenSlipTests: XCTestCase {
    private func look(_ words: String) throws -> WrittenSlip.Look {
        let text = try XCTUnwrap(SlipText.pieces(of: words).first)
        let place = WrittenPlace(following: CGPoint(x: 700, y: 500), saying: nil, pointer: CGPoint(x: 674, y: 526), in: TwoDisplays.laptop.frame)
        return .init(slip: .init(text: text), spot: place.spot(for: text.size))
    }

    /// What is painted right of the ember, in points.
    private func painted(in host: NSView) throws -> CGRect {
        host.layoutSubtreeIfNeeded()
        let picture = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: picture)
        let scale = CGFloat(picture.pixelsWide) / host.bounds.width
        let start = Int((host.bounds.midX + CompanionMetrics.bubbleGap - 3) * scale)
        var box = CGRect.null
        for y in 0 ..< picture.pixelsHigh {
            for x in start ..< picture.pixelsWide where (picture.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.02 {
                box = box.union(CGRect(x: x, y: y, width: 1, height: 1))
            }
        }
        return box.isNull ? .null : box.applying(CGAffineTransform(scaleX: 1 / scale, y: 1 / scale))
    }

    private func isSame(_ one: CGRect, _ other: CGRect) -> Bool {
        abs(one.minX - other.minX) < 2 && abs(one.minY - other.minY) < 2 && abs(one.width - other.width) < 3 && abs(one.height - other.height) < 3
    }

    func testOneSentenceNeverStretchesIntoTheNext() async throws {
        let model = CompanionModel()
        (model.isMotionReduced, model.written) = (true, try look("Click Save."))
        let host = NSHostingView(rootView: CompanionView(model: model))
        host.sizingOptions = []
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: CompanionMetrics.stageSize), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(300))
        let first = try painted(in: host)
        model.written = try look("Then wait until the page is there again, and choose the second one from the left.")
        var between: [CGRect] = []
        for _ in 0 ..< 12 {
            between += [try painted(in: host)]
            try await Task.sleep(for: .milliseconds(12))
        }
        try await Task.sleep(for: .milliseconds(400))
        let second = try painted(in: host)
        XCTAssertGreaterThan(second.width, first.width + 40)
        XCTAssertGreaterThan(second.height, first.height + 10)
        // For a moment the one fades while the other comes, each in its own size.
        for box in between { XCTAssertTrue([first, second, first.union(second)].contains { isSame($0, box) }, "\(box) between \(first) and \(second)") }
    }

    func testItIsCreamPaperOnADarkMac() throws {
        func pixels(_ scheme: ColorScheme) throws -> [UInt8] {
            let view = WrittenSlip(look: try look("Click Save.")).frame(width: 300, height: 120).environment(\.colorScheme, scheme)
            let image = try XCTUnwrap(ImageRenderer(content: view).cgImage)
            return [UInt8](try XCTUnwrap(image.dataProvider?.data as Data?))
        }
        let (light, dark) = try (pixels(.light), pixels(.dark))
        XCTAssertEqual(light.count, dark.count)
        XCTAssertLessThanOrEqual(zip(light, dark).map { abs(Int($0) - Int($1)) }.max() ?? 0, 1)
        XCTAssertGreaterThan(light.max() ?? 0, 200, "something is painted")
    }

    /// The size that the place is found for is the size that is drawn, or a slip could still stick out of the screen.
    func testTheMeasuredSizeIsTheSizeOnTheScreen() async throws {
        for words in ["Click Save.", "Then wait until the page is there again, and choose the second one from the left.", "点击右上角的分享按钮，然后在弹出的列表里选择导出为文档。", "Done 🙂"] {
            let look = try look(words)
            let host = NSHostingView(rootView: CompanionView(model: CompanionModel()))
            host.rootView.model.written = look
            host.setFrameSize(CompanionMetrics.stageSize)
            try await Task.sleep(for: .milliseconds(300))
            let box = try painted(in: host)
            XCTAssertEqual(box.width, look.slip.text.size.width, accuracy: 6, words)
            XCTAssertEqual(box.height, look.slip.text.size.height, accuracy: 6, words)
            XCTAssertEqual(box.midX - CompanionMetrics.stageSize.width / 2, look.spot.offset.width, accuracy: 3, words)
            XCTAssertEqual(box.midY - CompanionMetrics.stageSize.height / 2, look.spot.offset.height, accuracy: 3, words)
        }
    }
}
