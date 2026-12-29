import SwiftUI
import XCTest
@testable import Wisp

/// What a guide looks like. Set WISP_SHOTS to a folder to get the pictures.
@MainActor
final class GuideShots: XCTestCase {
    func testRenderTheTick() throws {
        guard let folder = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let sheet = HStack(spacing: 0) {
            ForEach([Color.white, Color(white: 0.13), Theme.sage, Color(red: 0.2, green: 0.4, blue: 0.8)], id: \.self) { ground in
                VStack(spacing: 12) { ForEach([0.35, 0.7, 1], id: \.self) { GuideTickView(progress: $0) } }.padding(16).background(ground)
            }
        }
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 3
        let png = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage)).representation(using: .png, properties: [:])
        try XCTUnwrap(png).write(to: URL(filePath: "\(folder)/tick.png"))
    }
}
