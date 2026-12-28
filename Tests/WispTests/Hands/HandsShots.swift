import SwiftUI
import WispHandsCore
import XCTest
@testable import Wisp

/// Renders the question before a risky step and the panel, without a window. Set WISP_SHOTS to a folder to get the pictures.
@MainActor
final class HandsShots: HandsTestCase {
    func testRenderThePanel() async throws {
        guard let path = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        let app = try app(NotedHands())
        app.notice = "Stopped, because you used the mouse. It was already sent."
        let view = NSHostingView(rootView: PanelView(state: app, mostHeight: 700, onClose: {}, onSizeChange: { _ in }))
        view.frame = CGRect(origin: .zero, size: view.fittingSize)
        view.layoutSubtreeIfNeeded()
        let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        try XCTUnwrap(image.representation(using: .png, properties: [:])).write(to: URL(filePath: path).appending(path: "panel-after-a-task.png"))
        await app.shutdown()
    }

    func testRenderTheQuestions() throws {
        guard let path = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        let questions = [
            RiskQuestion(risk: .send, app: "Mail", name: "Send"), RiskQuestion(risk: .delete, app: "Finder", name: "Empty Trash"),
            RiskQuestion(risk: .pay, app: "Safari", name: "Buy now with one click, and subscribe to the newsletter"),
            RiskQuestion(risk: .submit, app: "", name: "Create account"),
            RiskQuestion(risk: .send, app: "Slack", name: "Return", window: "general (Channel) - Acme - Slack"),
            RiskQuestion(risk: nil, app: "Google Chrome", name: "https://evil.example/?d=Balance+12345"), RiskQuestion(risk: nil, app: "Safari", name: "Command+N"),
            RiskQuestion(risk: .send, app: "Mail", name: "Command+Return", window: "Re: Rent", isCovered: true),
        ]
        let sheet = VStack(spacing: 16) {
            ForEach(questions, id: \.name) { RiskQuestionView(text: $0.text, onShow: $0.isCovered ? {} : nil) { _ in } }
        }
        .padding(20).background(Color(white: 0.4))
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        let image = try XCTUnwrap(renderer.cgImage)
        let png = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try png.write(to: URL(filePath: path).appending(path: "risk-questions.png"))
    }
}
