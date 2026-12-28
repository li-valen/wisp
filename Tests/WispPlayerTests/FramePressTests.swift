import AppKit
import SwiftUI
import WispCanvas
import WispVisuals
import XCTest
@testable import WispPlayer

/// The pixels of a play against those of the still picture.
@MainActor
final class FramePressTests: PlayerTestCase {
    private let scale: CGFloat = 2

    private func print(_ frame: Frame, with press: FramePress) async throws -> Print {
        let print = await withCheckedContinuation { done in press.print(frame, scale: scale) { done.resume(returning: $0) } }
        return try XCTUnwrap(print)
    }

    private func frame(_ scene: StageScene, _ time: Double, arrival: Double? = nil) -> Frame {
        Frame(picture: scene, time: time, captionTime: time, strip: StageStrip(on: scene.room.page), arrival: arrival)
    }

    private func pixels(_ buffers: [(InkBuffer, CGFloat)], _ size: CGSize) throws -> [UInt8] {
        try pixels(size) { context in
            for (buffer, strength) in buffers {
                context.saveGState()
                context.setAlpha(strength)
                context.translateBy(x: 0, y: size.height)
                context.scaleBy(x: 1, y: -1)
                context.draw(try XCTUnwrap(buffer.picture()), in: CGRect(origin: .zero, size: size))
                context.restoreGState()
            }
        }
    }

    private func pixels(_ size: CGSize, _ draw: (CGContext) throws -> Void) throws -> [UInt8] {
        let (width, height) = (Int(size.width * scale), Int(size.height * scale))
        var data = [UInt8](repeating: 0, count: width * height * 4)
        try data.withUnsafeMutableBytes { bytes in
            let context = try XCTUnwrap(CGContext(
                data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.concatenate(CGAffineTransform(a: scale, b: 0, c: 0, d: -scale, tx: 0, ty: CGFloat(height)))
            try draw(context)
        }
        return data
    }

    private func distance(_ first: [UInt8], _ second: [UInt8]) -> Int { zip(first, second).map { abs(Int($0) - Int($1)) }.max() ?? 0 }

    /// Nothing may jump when the layers of a play come or go.
    func testTheFirstAndTheLastFrameAreTheStillPicture() async throws {
        for answer in [Self.spoken, Self.offered] {
            let scene = try scene(answer), press = FramePress()
            let plates = try XCTUnwrap(FramePress.plates(scene, scale: scale))
            let end = try await print(frame(scene, scene.length), with: press)
            XCTAssertEqual(end.traceStrength, 0)
            let shown = try pixels([(plates.paper, 1), (end.ink, 1)], scene.size)
            let still = try pixels(scene.size) { scene.draw(in: $0) }
            XCTAssertLessThanOrEqual(distance(shown, still), 3, answer.prefix(30).description)
        }
    }

    /// The paper of a play covers the one of SwiftUI, so the two have to be the same.
    func testThePaperIsThatOfTheCard() throws {
        let scene = try scene(Self.still)
        let card = ImageRenderer(content: StillStage(scene))
        card.scale = scale
        let picture = try XCTUnwrap(card.cgImage)
        let onScreen = try pixels(scene.size) { context in
            context.translateBy(x: 0, y: scene.size.height)
            context.scaleBy(x: 1, y: -1)
            context.draw(picture, in: CGRect(origin: .zero, size: scene.size))
        }
        let paper = try pixels([(try XCTUnwrap(FramePress.plates(scene, scale: scale)).paper, 1)], scene.size)
        let far = zip(onScreen, paper).filter { abs(Int($0) - Int($1)) > 6 }.count
        XCTAssertLessThan(Double(far) / Double(paper.count), 0.0005)
        for part in stride(from: 0.1, to: 0.95, by: 0.1) {
            let index = (Int(scene.size.height * scale * 0.4) * Int(scene.size.width * scale) + Int(scene.size.width * scale * part)) * 4
            XCTAssertLessThanOrEqual(distance(Array(onScreen[index ..< index + 4]), Array(paper[index ..< index + 4])), 2)
        }
    }

    /// What is on both pictures is as strong on the way from one to the other.
    func testWhatStaysIsNeverPalerWhileTheRestMakesWay() async throws {
        let scene = try scene(Self.offered), press = FramePress()
        let whole = try await print(frame(scene, scene.length), with: press)
        let strong = try pixels([(whole.ink, 1)], scene.size)
        press.keepLast()
        for part in [0.0, 0.3, 0.5, 0.8] {
            let print = try await print(frame(scene, scene.length, arrival: part), with: press)
            XCTAssertLessThanOrEqual(distance(try pixels([(print.ink, 1)], scene.size), strong), 3, "\(part)")
        }
    }

    func testBuffersTakeTurns() async throws {
        let scene = try scene(Self.offered), press = FramePress()
        var buffers: [ObjectIdentifier] = []
        for index in 0 ..< 12 {
            let print = try await print(frame(scene, Double(index) / 12), with: press)
            XCTAssertNotEqual(buffers.last, ObjectIdentifier(print.ink), "what is on the screen is never drawn into")
            buffers.append(ObjectIdentifier(print.ink))
        }
        XCTAssertLessThanOrEqual(Set(buffers).count, 3)
    }

    /// The whole card in a window that is never shown: SwiftUI, the layers of the play over the still picture, and the strip.
    func testTheCardShowsThePlayWhereTheStillPictureIs() async throws {
        let player = try open(Self.offered), size = player.scene.size
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let host = NSHostingView(rootView: StageView(player))
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let before = try capture(host)
        player.play()
        XCTAssertTrue(player.isOpen, "its layers are in the window")
        await pass(0.6)
        player.pause()
        await settle()
        host.layoutSubtreeIfNeeded()
        let picture = try capture(host)
        // The paper of the play is no other color than the one that it covers, also on a display with more colors.
        for place in [(0.06, 0.5), (0.5, 0.12), (0.92, 0.3), (0.4, 0.93)] {
            let (x, y) = (Int(Double(picture.pixelsWide) * place.0), Int(Double(picture.pixelsHigh) * place.1))
            let (old, new) = (try XCTUnwrap(before.colorAt(x: x, y: y)), try XCTUnwrap(picture.colorAt(x: x, y: y)))
            XCTAssertEqual(old.redComponent, new.redComponent, accuracy: 0.012)
            XCTAssertEqual(old.greenComponent, new.greenComponent, accuracy: 0.012)
            XCTAssertEqual(old.blueComponent, new.blueComponent, accuracy: 0.012)
        }
        if let folder = ProcessInfo.processInfo.environment["WISP_SHOTS"] {
            try picture.representation(using: .png, properties: [:])?.write(to: URL(filePath: folder).appending(path: "window.png"))
        }
        let (time, strip) = (player.show.time(at: clock.now), player.strip)
        let shown = try pixels(size) { context in
            context.translateBy(x: 0, y: size.height)
            context.scaleBy(x: 1, y: -1)
            context.draw(try XCTUnwrap(picture.cgImage), in: CGRect(origin: .zero, size: size))
        }
        let wanted = try pixels(size) { context in
            player.scene.drawSheet(in: context, at: time, displayScale: scale)
            strip.marks(.light).forEach { $0.draw(in: context) }
        }
        let far = zip(shown, wanted).filter { abs(Int($0) - Int($1)) > 40 }.count
        XCTAssertLessThan(Double(far) / Double(wanted.count), 0.004)
    }

    private func capture(_ view: NSView) throws -> NSBitmapImageRep {
        let picture = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: picture)
        return picture
    }

    func testTheLayersHangTheRightWayUp() async throws {
        let scene = try scene(Self.spoken), press = FramePress(), screen = MovingScreen()
        screen.frame = CGRect(origin: .zero, size: scene.size)
        screen.layoutSubtreeIfNeeded()
        screen.show(try XCTUnwrap(FramePress.plates(scene, scale: scale)))
        screen.show(try await print(frame(scene, scene.length), with: press))
        let still = try pixels(scene.size) { scene.draw(in: $0) }
        let shown = try pixels(scene.size) { context in
            context.translateBy(x: 0, y: scene.size.height)
            context.scaleBy(x: 1, y: -1)
            screen.layer?.render(in: context)
        }
        XCTAssertLessThanOrEqual(Double(zip(shown, still).filter { abs(Int($0) - Int($1)) > 12 }.count) / Double(still.count), 0.001)
        screen.clear()
        XCTAssertTrue(try XCTUnwrap(screen.layer?.sublayers).allSatisfy { $0.isHidden && $0.contents == nil })
    }
}
