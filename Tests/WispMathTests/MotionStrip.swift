import AppKit
import XCTest
@testable import WispMath

/// `SHEET=<folder> swift test --filter MotionStrip` draws moments of a few changes side by side, to judge motion by eye.
final class MotionStrip: XCTestCase {
    func testDraw() async throws {
        guard let folder = ProcessInfo.processInfo.environment["SHEET"] else { throw XCTSkip("Set SHEET to a folder") }
        await MathRenderer.warmUp()
        let size = CGSize(width: 960, height: 460)
        let board = MathBoard(title: "Nilpotent maps").adding("N^k = 0", note: "for some $k$").adding(#"Nv = \lambda v"#, note: #"$v \ne 0$"#).adding(#"\lambda^k v = N^k v = 0"#)
        let more = board.adding(#"\lambda = 0"#, note: "only eigenvalue")
        func laid(_ board: MathBoard, settled: Bool = false) -> LaidOutMathBoard { MathBoardLayout.layout(board, in: size, isSettled: settled) }
        let changes: [(String, MathBoardMotion, Bool)] = [
            ("enter", MathBoardMotion(laid(board), at: 10), false),
            ("grow", MathBoardMotion(laid(board), at: 0).advanced(to: laid(more), at: 10), false),
            ("focus", MathBoardMotion(laid(more), at: 0).advanced(to: laid(more.focusing("2")), at: 10), false),
            ("settle", MathBoardMotion(laid(more), at: 0).advanced(to: laid(more, settled: true), at: 10), false),
            ("reduced", MathBoardMotion(laid(board), at: 0).advanced(to: laid(more), at: 10), true),
        ]
        let moments: [TimeInterval] = [0.01, 0.05, 0.09, 0.13, 0.18, 0.27]
        for (name, motion, isReduced) in changes {
            let pixels = Pixels(1936, 1428) { cg in
                for (index, moment) in moments.enumerated() {
                    cg.saveGState()
                    cg.translateBy(x: CGFloat(index % 2) * 976, y: CGFloat(index / 2) * 476)
                    cg.clip(to: CGRect(origin: .zero, size: size))
                    MathBoardPainter(theme: .light, scene: motion.scene(at: 10 + moment, isReduced: isReduced), cg: cg).paint()
                    cg.restoreGState()
                }
            }
            let image = NSBitmapImageRep(cgImage: try XCTUnwrap(pixels.context.makeImage()))
            try image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("motion-\(name).png"))
        }
    }
}
