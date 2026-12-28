import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import WispCanvas
import WispVisuals
import XCTest
@testable import WispPlayer

/// `WISP_SHOTS=<folder> swift test --filter PlayerShots` renders what the player shows, without a window.
@MainActor
final class PlayerShots: PlayerTestCase {
    private static let gap: CGFloat = 14

    private func folder() throws -> URL {
        guard let path = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        let folder = URL(filePath: path, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func save(_ size: CGSize, scale: CGFloat = 2, _ file: URL, _ draw: (CGContext) -> Void) throws {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
            space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.concatenate(CGAffineTransform(a: scale, b: 0, c: 0, d: -scale, tx: 0, ty: size.height * scale))
        draw(context)
        let target = try XCTUnwrap(CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(target, try XCTUnwrap(context.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(target))
    }

    /// Every face of the strip on a piece of paper, three times as large.
    func testRenderTheStrip() throws {
        let file = try folder().appending(path: "strip.png")
        let page = InkPage(size: StageRoom.paper(for: .plot), title: "")
        let faces: [(StripFace, StripButton?)] = [
            (.offer(.animation), nil), (.offer(.animation), .play), (.offer(.steps), nil), (.offer(.again), nil), (.asking, nil), (.failed, nil),
            (.controls(.init(isRunning: true, part: 0, ticks: [0.42])), nil), (.controls(.init(isRunning: true, part: 0.3, ticks: [0.42])), .play),
            (.controls(.init(isRunning: false, part: 0.66, ticks: [0.42, 0.8], speed: .slow)), .speed),
            (.controls(.init(isRunning: false, part: 1, ticks: [0.42], speed: .fast)), .track),
        ]
        let (cell, theme) = (CGSize(width: 182, height: 40), CanvasTheme.light)
        try save(CGSize(width: cell.width * 2, height: cell.height * 5), scale: 4, file) { context in
            context.setFillColor(theme.paper.cgColor)
            context.fill(CGRect(x: 0, y: 0, width: 900, height: 900))
            for (index, item) in faces.enumerated() {
                let strip = StageStrip(on: page, face: item.0, hovered: item.1)
                context.saveGState()
                context.translateBy(
                    x: CGFloat(index % 2) * cell.width + 16 - strip.frame.minX, y: CGFloat(index / 2) * cell.height + 7 - strip.frame.minY
                )
                strip.marks(theme).forEach { $0.draw(in: context) }
                context.restoreGState()
            }
        }
    }

    /// Six moments of a play the way its layers show them, from the finished picture and back to it.
    func testRenderPlays() throws {
        let folder = try folder()
        for (name, answer) in Self.answers {
            let scene = try scene(answer), size = scene.size, plates = try XCTUnwrap(FramePress.plates(scene, scale: 2))
            let show = Show(scene.reel).played(at: 0, along: .end)
            let sheet = CGSize(width: size.width * 3 + Self.gap * 4, height: size.height * 2 + Self.gap * 3)
            try save(sheet, scale: 1, folder.appending(path: "\(name).png")) { context in
                for index in 0 ..< 6 {
                    let part = Double(index) / 5, wall = Show.fade + (show.playback.length - 0.001) * part, isOver = index == 5
                    let time = isOver ? scene.length : show.time(at: wall)
                    let face = isOver ? StripFace.offer(.again) : .controls(.init(isRunning: true, part: part, ticks: show.ticks))
                    let frame = Frame(picture: scene, time: time, captionTime: time, strip: StageStrip(on: scene.room.page, face: face), lit: index == 2 ? "f" : nil)
                    context.saveGState()
                    context.translateBy(x: Self.gap + CGFloat(index % 3) * (size.width + Self.gap), y: Self.gap + CGFloat(index / 3) * (size.height + Self.gap))
                    for (buffer, strength) in [(plates.paper, 1), (plates.traces, scene.traceStrength(at: time))] {
                        guard let picture = buffer?.picture() else { continue }
                        context.saveGState()
                        context.setAlpha(strength)
                        context.translateBy(x: 0, y: size.height)
                        context.scaleBy(x: 1, y: -1)
                        context.draw(picture, in: CGRect(origin: .zero, size: size))
                        context.restoreGState()
                    }
                    frame.draw(in: context)
                    context.restoreGState()
                }
            }
        }
    }

    /// The card at rest, as SwiftUI shows it.
    func testRenderCards() throws {
        let folder = try folder()
        for (name, answer) in Self.answers {
            var rest = StagePlayer.Rest()
            (rest.face, rest.lit) = (.offer(name == "turn" ? .steps : .animation), name == "slope" ? "l" : nil)
            let renderer = ImageRenderer(content: StillStage(try scene(answer), rest: rest))
            renderer.scale = 2
            let picture = try XCTUnwrap(NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage)).representation(using: .png, properties: [:]))
            try picture.write(to: folder.appending(path: "\(name)-card.png"))
        }
    }

    private static let answers = [
        ("slope", spoken.replacingOccurrences(of: "1.5\n", with: "1.5 \"The second point slides in\"\n") + "\n@put m (f(1+h)-f(1))/h \"slope\""),
        ("turn", offered),
        ("many", """
        @board plot "How the terms of a Taylor polynomial add up, one after the other" -7..7 -3..3 play
        @put f sin(x) "\\sin x"
        @put n 3 "n"
        @put d 0.000123 "largest error on this interval"
        @put p sum(k,0,n,(-1)^k*x^(2k+1)/(2k+1)!) "$T_{2n+1}$" sage
        @move run n 0 slow "One more term each time, and it stays with the curve for longer"
        """),
    ]
}
