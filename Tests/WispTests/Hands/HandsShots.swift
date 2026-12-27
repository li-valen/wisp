import SwiftUI
import WispHandsCore
import XCTest
@testable import Wisp

/// Renders the question before a risky step, without a window. Set WISP_SHOTS to a folder to get the pictures.
@MainActor
final class HandsShots: XCTestCase {
    func testRenderTheQuestions() throws {
        guard let path = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        let questions = [
            RiskQuestion(risk: .send, app: "Mail", name: "Send"), RiskQuestion(risk: .delete, app: "Finder", name: "Empty Trash"),
            RiskQuestion(risk: .pay, app: "Safari", name: "Buy now with one click, and subscribe to the newsletter"),
            RiskQuestion(risk: .submit, app: "", name: "Create account"),
        ]
        let sheet = VStack(spacing: 16) {
            ForEach(questions, id: \.name) { RiskQuestionView(text: $0.text) { _ in } }
        }
        .padding(20).background(Color(white: 0.4))
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        let image = try XCTUnwrap(renderer.cgImage)
        let png = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try png.write(to: URL(filePath: path).appending(path: "risk-questions.png"))
    }
}
