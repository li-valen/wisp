import SwiftUI
import XCTest
@testable import Wisp

/// What the slip looks like, and where it hangs on two displays. Set WISP_SHOTS to a folder to get the pictures.
@MainActor
final class WorkSlipShots: XCTestCase {
    private static let steps: [WorkNews.Step] = [
        .init(words: "Opening Calendar", state: .done), .init(words: "Clicking Add", state: .failed), .init(words: "Choosing New Event", state: .done),
        .init(words: "Typing into Calendar", state: .underWay),
    ]
    private static let working = WorkSlip("Typing into Calendar", buttons: [.init(name: "Stop") {}])

    private func write(_ view: some View, _ name: String, scale: CGFloat = 2) throws {
        guard let folder = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        let png = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage)).representation(using: .png, properties: [:])
        try XCTUnwrap(png).write(to: URL(filePath: "\(folder)/\(name).png"))
    }

    func testRenderTheSlips() throws {
        let cross = WorkSlip.Button(name: "Close", sign: .cross) {}
        let slips = [
            Self.working, WorkSlip("Export as PDF, step 1", buttons: [.init(name: "Back") {}, .init(name: "Next") {}, cross]),
            WorkSlip("Choosing Share this project with everybody in the team", buttons: [.init(name: "Stop") {}]),
            WorkSlip("Waiting for you", buttons: [.init(name: "Stop") {}]), WorkSlip("Done in Calendar", isDone: true), WorkSlip("Only part of it is done"),
        ]
        try write(HStack(spacing: 0) {
            ForEach([Color.white, Color(white: 0.13)], id: \.self) { ground in
                VStack(spacing: 14) {
                    HandoverSlip()
                    ForEach(slips, id: \.words) { WorkSlipView(slip: $0) }
                    self.pointedAt
                }.padding(18).background(ground)
            }
        }, "work-slips")
    }

    private var pointedAt: some View {
        VStack(spacing: -2) {
            WorkSlipView(slip: Self.working, hovered: 0)
            WorkStepsView(steps: Self.steps)
        }
    }

    func testRenderTheIcon() throws {
        try write(HStack(spacing: 0) {
            ForEach([Color(white: 0.93), Color(white: 0.2)], id: \.self) { bar in
                HStack(spacing: 14) {
                    ForEach([StatusItem.icon, StatusItem.iconAtWork], id: \.self) { Image(nsImage: $0) }
                }
                .foregroundStyle(bar == Color(white: 0.2) ? .white : .black).padding(10).background(bar)
            }
        }, "menu-bar-icon", scale: 8)
    }

    /// The same browser on the display of a laptop with a camera, and on a large one.
    func testRenderWhereItHangs() throws {
        let laptop = Display(frame: CGRect(x: 0, y: 0, width: 1512, height: 982), visibleFrame: CGRect(x: 0, y: 70, width: 1512, height: 874), notch: 38)
        try write(desk(laptop, bar: 38), "on-14-inch", scale: 1)
        try write(desk(TwoDisplays.large, bar: 25), "on-a-monitor", scale: 1)
    }

    private func desk(_ display: Display, bar: CGFloat) -> some View {
        let size = display.frame.size, top = bar + 8
        // From the top, as the window would draw them.
        let tools = [CGRect(x: 90, y: top, width: 62, height: 28), CGRect(x: size.width / 2 - 260, y: top, width: 520, height: 28), CGRect(x: size.width - 190, y: top, width: 170, height: 28)]
        let controls = tools.map { CGRect(x: $0.minX, y: size.height - $0.maxY, width: $0.width, height: $0.height) }
        let frame = WorkSlipPlace(displays: [display], pointer: CGPoint(x: 700, y: 400), controls: controls).frame ?? .zero
        func at(_ rect: CGRect) -> CGPoint { CGPoint(x: rect.midX, y: rect.midY) }
        return ZStack(alignment: .topLeading) {
            Color(white: 0.97)
            Color(red: 0.72, green: 0.8, blue: 0.88).frame(height: bar)
            Color(white: 0.9).frame(height: 44).offset(y: bar)
            if display.notch > 0 { RoundedRectangle(cornerRadius: 9).fill(.black).frame(width: 190, height: 47).position(x: size.width / 2, y: 14) }
            ForEach(tools, id: \.minX) { tool in RoundedRectangle(cornerRadius: 7).fill(Color(white: 0.78)).frame(width: tool.width, height: tool.height).position(at(tool)) }
            self.pointedAt.position(x: frame.midX, y: size.height - frame.maxY + 44 + (WorkStepsView.size(for: 4).height - 2 - 44) / 2)
        }
        .frame(width: size.width, height: 300, alignment: .topLeading).clipped()
    }
}
