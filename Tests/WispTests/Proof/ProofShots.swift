import SwiftUI
import WispCore
import XCTest
@testable import Wisp

/// Renders a checked proof and the line in the panel, without a window. Set WISP_SHOTS to a folder to get the pictures.
@MainActor
final class ProofShots: XCTestCase {
    private func folder() throws -> URL {
        guard let path = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        return URL(filePath: path)
    }

    /// The places are pixels of the sharp picture, as Claude would give them.
    func testRenderMarksOnTheProofs() async throws {
        let answers = [
            "1-projection": "@underline 647 856 364 \"gap\"\n", "3-commuting": "@underline 1183 734 440 \"gap\"\n",
            "4-nilpotent": "@box 636 722 1150 44 \"gap\"\n", "5-eigenvectors": "@underline 602 790 1176 \"check this\"\n",
        ]
        let folder = try folder(), trials = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appending(path: "Trials/proofs")
        let display = TwoDisplays.laptop
        for (name, answer) in answers {
            let screen = try XCTUnwrap(NSImage(contentsOf: trials.appending(path: name + ".png")))
            let native = try XCTUnwrap(screen.cgImage(forProposedRect: nil, context: nil, hints: nil))
            let size = ScreenCapture.pictureSize(for: PixelSize(width: native.width, height: native.height), maxEdge: ScreenCapture.sharpEdge)
            let sharp = SyntheticScreen.scaled(native, to: size), usual = SyntheticScreen.scaled(native, to: TwoDisplays.laptopPicture)
            let taken = try await ScreenCapture.develop(
                [Shot(displayFrame: display.frame, hidesWisp: true, take: { usual }, takeSharp: { sharp })], []
            )
            let drawings = Drawings(displays: { [display] }, pointer: { CGPoint(x: 300, y: 300) })
            _ = drawings.begin(question: "Check my proof", on: await taken.sharpened(), isDrawing: true, marksStay: true)
            try await Task.sleep(for: .milliseconds(400))  // the texture of the picture
            _ = drawings.words(in: answer) + drawings.finish()
            try save(
                Image(nsImage: screen).resizable().frame(width: display.frame.width, height: display.frame.height)
                    .overlay(alignment: .topLeading) { MarksLayer(screen: drawings.screens[0], progress: 1) },
                folder.appending(path: "proof-\(name).png")
            )
        }
    }

    func testRenderTheLineInThePanel() async throws {
        let folder = try folder()
        let proofs = ProofDesk(readSelection: { nil })
        _ = try await proofs.prepare("Check my proof", on: [], model: .haiku, isDrawing: true)
        proofs.follow(Conversation().adding(Exchange(user: "Check my proof", assistant: "Zero is left out.")))
        let panel = VStack(alignment: .leading, spacing: 8) {
            Text("Model: \(ClaudeModel.haiku.displayName)")
            ProofTip(proofs: proofs, model: .haiku)
            Text("Model: \(ClaudeModel.opus.displayName)")
            ProofTip(proofs: proofs, model: .opus)
        }
        .padding(16).frame(width: PanelView.width, alignment: .leading)
        .font(Theme.bodyFont).foregroundStyle(Theme.plum).background(Theme.cream)
        try save(panel, folder.appending(path: "proof-panel.png"))
    }

    private func save(_ view: some View, _ file: URL) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        let image = try XCTUnwrap(renderer.cgImage)
        try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])).write(to: file)
    }
}
