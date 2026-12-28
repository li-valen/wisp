import AppKit
import SwiftUI
import WispCore
import WispDoor
import WispHandsCore
import XCTest
@testable import Wisp

/// Renders what the person sees of it: the row under More, the slip while Wisp thinks, and the question before a risky step. No window opens.
/// Set WISP_SHOTS to a folder to get the pictures.
@MainActor
final class DoorShots: DoorAppCase {
    private func folder() throws -> URL {
        guard let path = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        return URL(filePath: path)
    }

    private func save(_ view: some View, _ file: URL) throws {
        let host = NSHostingView(rootView: view.environment(\.colorScheme, .light))
        host.frame = CGRect(origin: .zero, size: host.fittingSize)
        host.layoutSubtreeIfNeeded()
        let image = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: image)
        try XCTUnwrap(image.representation(using: .png, properties: [:])).write(to: file)
    }

    private func row(_ door: Door, asks: Bool = true, copied: Bool? = nil) -> some View {
        DoorRow(door: door, clipboard: Clipboard { _ in true }, asksBeforeRisky: asks, copied: copied)
            .frame(width: PanelView.width - 36).padding(18).font(Theme.bodyFont).foregroundStyle(Theme.ink.ink.color)
            .background(Theme.ink.paper.color)
    }

    func testRenderTheRow() async throws {
        let folder = try folder()
        let (off, on, used) = (Door(), Door(at: address), Door(at: DoorAddress(folder: address.folder.appending(path: "b"))))
        let broken = Door(at: DoorAddress(folder: address.folder.appending(path: String(repeating: "a", count: 90))))
        let taken = Door(at: address)
        [on, used, broken, taken].forEach { $0.turn(on: true) }
        let guest = DoorClient(at: DoorAddress(folder: address.folder.appending(path: "b")))
        _ = await call(.status, by: guest)
        try save(VStack(alignment: .leading, spacing: 0) {
            row(off)
            row(off, asks: false)
            row(on)
            row(on, copied: true)
            row(on, copied: false)
            row(used)
            row(broken)
            row(taken)
        }, folder.appending(path: "door-row.png"))
        [on, used, broken, taken].forEach { $0.close() }
    }

    func testRenderThePanel() async throws {
        let folder = try folder()
        for isOn in [false, true] {
            door = Door(at: address)
            let app = try app(NotedHands())
            app.isPanelOpen = true
            app.isShowingMore = true
            app.door.turn(on: isOn)
            try save(PanelView(state: app, mostHeight: 1600, onClose: {}, onSizeChange: { _ in }), folder.appending(path: "door-panel-\(isOn ? "on" : "off").png"))
            app.isPanelOpen = false
            await app.shutdown()
        }
    }

    func testRenderTheSlipsAndTheQuestion() throws {
        let folder = try folder()
        let long = "open the preview in Safari, go to the page with the prices, compare them with the table in the spec and tell me every number that is not the same"
        let slips = [
            SlipText.question("open the preview and tell me what you see", from: "Claude Code"), SlipText.question(long, from: "Claude Code"),
            SlipText.question("open Notes", from: "Terminal"), SlipText.question("open Notes"),
        ].compactMap { $0 }
        let looks = slips.map { WrittenSlip.Look(slip: .init(text: $0, isQuestion: true), spot: .init(side: .right, offset: .zero)) }
        let ask = RiskQuestion(risk: .send, app: "Mail", name: "Send", window: "Re: Friday")
        var signed = ask
        signed.asker = "Claude Code"
        try save(VStack(alignment: .leading, spacing: 18) {
            ForEach(looks, id: \.slip.id) { WrittenSlip(look: $0) }
            RiskQuestionView(text: signed.text) { _ in }
            RiskQuestionView(text: ask.text) { _ in }
        }.padding(24).background(Color(white: 0.92)), folder.appending(path: "door-slips.png"))
    }
}
