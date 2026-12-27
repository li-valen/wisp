import SwiftUI
import WispCore
import XCTest
@testable import Wisp

/// Renders a checked proof and the line in the panel, without a window. Set WISP_SHOTS to a folder to get the pictures.
@MainActor
final class ProofShots: ProofTestCase {
    private func output() throws -> URL {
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
        let folder = try output(), trials = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appending(path: "Trials/proofs")
        let display = TwoDisplays.laptop
        for (name, answer) in answers {
            let screen = try XCTUnwrap(NSImage(contentsOf: trials.appending(path: name + ".png")))
            let native = try XCTUnwrap(screen.cgImage(forProposedRect: nil, context: nil, hints: nil))
            let edge = ScreenCapture.sharpEdge(via: .apiKey)
            let size = ScreenCapture.pictureSize(for: PixelSize(width: native.width, height: native.height), maxEdge: edge)
            let sharp = SyntheticScreen.scaled(native, to: size), usual = SyntheticScreen.scaled(native, to: TwoDisplays.laptopPicture)
            let taken = try await ScreenCapture.develop(
                [Shot(displayFrame: display.frame, hidesWisp: true, take: { usual }, takeSharp: { _ in sharp })], []
            )
            let drawings = Drawings(displays: { [display] }, pointer: { CGPoint(x: 300, y: 300) })
            _ = drawings.begin(question: "Check my proof", on: await taken.sharpened(upTo: edge), isDrawing: true, marksStay: true)
            try await eventually("the picture was read") { drawings.screens[0].texture != nil }
            _ = drawings.words(in: answer) + drawings.finish()
            try save(
                Image(nsImage: screen).resizable().frame(width: display.frame.width, height: display.frame.height)
                    .overlay(alignment: .topLeading) { MarksLayer(screen: drawings.screens[0], progress: 1) },
                folder.appending(path: "proof-\(name).png")
            )
        }
    }

    /// The panel as it is after a check with Fast. No window is opened.
    func testRenderTheLineInThePanel() async throws {
        let file = try output().appending(path: "proof-panel.png")
        let app = try app()
        app.model = .haiku
        try await ask(app, "Check my proof")
        let host = NSHostingView(rootView: PanelView(state: app, onClose: {}, onSizeChange: { _ in }))
        host.frame = CGRect(x: 0, y: 0, width: PanelView.width, height: 900)
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(200))
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: file)
        await app.shutdown()
    }

    /// What the panel says about Accessibility during setup, where the button is next to it.
    func testRenderTheReasonForAccessibility() async throws {
        let permissions = Permissions(defaults: try settings(), reader: PermissionReader(
            screen: { true }, microphone: { true }, speech: { true }, accessibility: { false }
        ))
        permissions.refresh()
        let section = PermissionsSection(permissions: permissions, isShortcutBroken: false, next: .allow(.accessibility))
        try save(
            section.font(Theme.bodyFont).foregroundStyle(Theme.plum).padding(16).frame(width: PanelView.width).background(Theme.cream),
            try output().appending(path: "proof-accessibility.png")
        )
    }

    private func save(_ view: some View, _ file: URL) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        let image = try XCTUnwrap(renderer.cgImage)
        try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])).write(to: file)
    }
}
