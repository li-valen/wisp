import SwiftUI
import WispCore
import XCTest
@testable import Wisp

/// Renders the slip where it hangs after an answer, over a made-up app and without a window. Set WISP_SHOTS to a folder to get
/// the pictures. The answers go the whole way through `Drawings`.
@MainActor
final class HandoverShots: PlanTestCase {
    private struct Scene {
        let name: String
        let answer: String
        var question = "How do I share this?"
        var isOnMonitor = false
        var pointer = CGPoint(x: 700, y: 500)
        /// How long after the voice.
        var delay: Duration = .zero
    }

    private static let scenes = [
        Scene(name: "steps", answer: "@step 1 90 212 \"Open Reports\"\n@step 2 1293 80 \"Share\"\nFirst this, then that.\n"),
        Scene(name: "point", answer: "@point 1293 80 \"Share\"\nUp here.\n"),
        // The companion would have left after 2.5 seconds if the slip were not there.
        Scene(name: "point-after-5-seconds", answer: "@point 1293 80 \"Share\"\nUp here.\n", delay: .seconds(5)),
        // The pointer rests where the slip of the picture before hangs.
        Scene(name: "pointer-in-the-way", answer: "@point 1293 80 \"Share\"\nUp here.\n", pointer: CGPoint(x: 1332, y: 860)),
        Scene(name: "left", answer: "@point 4 420 \"Show the sidebar\"\nAt the edge.\n"),
        Scene(name: "right", answer: "@point 1597 520 \"Next page\"\nAt the edge.\n"),
        Scene(name: "bottom", answer: "@point 800 1030 \"Notes, in the Dock\"\nDown there.\n"),
        Scene(name: "corner", answer: "@point 1598 898 \"Zoom\" s2\nIn the corner.\n", isOnMonitor: true),
        Scene(name: "monitor", answer: "@circle 1475 20 90 30 \"Export\" s2\nThis one.\n", isOnMonitor: true),
        Scene(name: "why", answer: "@underline 317 440 260 \"by linearity\"\nBecause of this.\n", question: "Why does this line follow?"),
    ]

    func testRenderTheSlip() async throws {
        guard let folder = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        for scheme in [ColorScheme.light, .dark] {
            let mode = scheme == .dark ? "dark" : "light"
            for scene in Self.scenes { try await render(scene, scheme, to: URL(filePath: "\(folder)/slip-\(scene.name)-\(mode).png")) }
            let states = HStack(spacing: 10) {
                Text("Share").font(Theme.labelFont).foregroundStyle(Theme.plum)
                    .padding(.horizontal, PaperSlip.padding.width).padding(.vertical, PaperSlip.padding.height).background { PaperSlip() }
                HandoverSlip()
                HandoverSlip(isHovered: true)
                HandoverSlip(isHovered: true, isPressed: true)
            }
            try save(states.padding(18).background(scheme == .dark ? Color(white: 0.13) : .white).environment(\.colorScheme, scheme),
                     URL(filePath: "\(folder)/slip-states-\(mode).png"), scale: 4)
        }
    }

    private func render(_ scene: Scene, _ scheme: ColorScheme, to file: URL) async throws {
        let display = scene.isOnMonitor ? TwoDisplays.monitor : TwoDisplays.laptop
        let screens = TwoDisplays.pictures()
        let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { scene.pointer })
        let model = CompanionModel()
        model.isMotionReduced = true
        let home = CompanionMotion.home(beside: scene.pointer, in: TwoDisplays.laptop.frame)
        var companion = home
        drawings.onPoint = { target in
            guard let place = screens.place(of: target, on: TwoDisplays.all.map(\.frame)) else { return XCTFail("nowhere") }
            let perch = Perch(target: place, label: target.label, screen: display.frame)
            (companion, model.pose) = (perch.center, .init(rotation: perch.rotation))
            model.bubble = .init(text: perch.label, placement: perch.placement)
        }
        drawings.handover.canAct = { true }
        _ = drawings.begin(question: scene.question, on: screens, isDrawing: true)
        drawings.handover.answered(drawings.words(in: scene.answer) + drawings.finish())
        drawings.voiceEnded()
        // What `AppState.respond` does next.
        let app = try app(with: drawings)
        let staying = Task {
            try await app.stayAtThePoint()
            (companion, model.bubble) = (home, nil)
        }
        try await Task.sleep(for: scene.delay)
        staying.cancel()
        let slip = drawings.handover.slip
        XCTAssertEqual(slip == nil, scene.name == "why")
        if let slip { XCTAssertTrue(display.visibleFrame.contains(slip) && !slip.contains(scene.pointer)) }
        let desk = desk(display, slip, drawings, model, companion, scheme).overlay(alignment: .topLeading) {
            PointerArrow().fill(.black).stroke(.white).frame(width: 12, height: 18)
                .offset(x: scene.pointer.x - display.frame.minX, y: display.frame.maxY - scene.pointer.y)
        }
        try save(desk.clipped().environment(\.colorScheme, scheme), file, scale: 1)
    }

    private func app(with drawings: Drawings) throws -> AppState {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: folder.appending(path: "settings").path))
        let connector = Connector(
            setup: try setup(), keyStore: KeyStore(read: { nil }, save: { _ in }, delete: {}),
            client: ClaudeClient(session: StubAPI.session()), defaults: defaults
        )
        return AppState(connector: connector, senses: Senses(
            permissions: Permissions(defaults: defaults, reader: .allGranted), dictation: Dictation(ears: ScriptedEars(SpokenScript())),
            speaker: Speaker(makeSynthesizer: { SilentSynthesizer() }), drawings: drawings
        ), defaults: defaults)
    }

    private func desk(
        _ display: Display, _ slip: CGRect?, _ drawings: Drawings, _ model: CompanionModel, _ companion: CGPoint, _ scheme: ColorScheme
    ) -> some View {
        let frame = display.frame
        return ZStack(alignment: .topLeading) {
            FakeApp(size: frame.size, isDark: scheme == .dark)
            ForEach(drawings.screens.filter { $0.displayFrame == frame }) { MarksLayer(screen: $0, progress: 1) }
            // The part that a Dock takes up.
            Rectangle().fill(.gray.opacity(0.3)).frame(width: frame.width, height: display.visibleFrame.minY - frame.minY)
                .offset(y: frame.maxY - display.visibleFrame.minY)
            if frame.contains(companion) {
                CompanionView(model: model).offset(
                    x: companion.x - frame.minX - CompanionMetrics.stageSize.width / 2,
                    y: frame.maxY - companion.y - CompanionMetrics.stageSize.height / 2
                )
            }
            if let slip {
                HandoverSlip().offset(x: slip.minX - frame.minX, y: frame.maxY - slip.maxY)
            }
        }
        .frame(width: frame.width, height: frame.height, alignment: .topLeading)
        .clipped()
    }

    private func save(_ view: some View, _ file: URL, scale: CGFloat) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        let image = try XCTUnwrap(renderer.cgImage)
        let png = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try png.write(to: file)
    }
}

/// With its tip at the top left.
private struct PointerArrow: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.addLines([
                rect.origin, CGPoint(x: rect.minX, y: rect.height * 0.85), CGPoint(x: rect.width * 0.35, y: rect.height * 0.65),
                CGPoint(x: rect.width, y: rect.height * 0.62),
            ])
            path.closeSubpath()
        }
    }
}
