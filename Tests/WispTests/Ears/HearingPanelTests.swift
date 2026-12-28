import SwiftUI
import WispCore
import XCTest
@testable import Wisp

/// What the panel says about the microphone and the language. `WISP_SHOTS=<folder>` renders it, without a window on the screen.
@MainActor
final class HearingPanelTests: EarsTestCase {
    private struct Sheet: View {
        let ears: EarSettings

        var body: some View {
            HearingSection(ears: ears)
                .padding(18)
                .frame(width: PanelView.width)
                .fixedSize(horizontal: false, vertical: true)
                .font(Theme.bodyFont)
                .foregroundStyle(Theme.ink.ink.color)
                .background { PaperSheet() }
        }
    }

    private func shown(_ ears: EarSettings) async -> NSWindow {
        ears.look()
        await ears.settle()
        return window(Sheet(ears: ears))
    }

    func testBothMenusNameWhatIsChosen() async throws {
        let ears = try ears()
        let before = texts(in: await shown(ears))
        XCTAssertEqual(before.filter { $0 == "Automatic" }.count, 2)
        XCTAssertTrue(before.contains("Your voice stays on this Mac."))
        ears.listen(with: Made.studio.id)
        ears.listen(for: "en")
        let after = texts(in: await shown(ears))
        for text in ["Microphone", "Studio Mic", "Language", "English"] { XCTAssertTrue(after.contains(text), text) }
        XCTAssertFalse(after.contains("Automatic"))
    }

    func testALanguageThatGoesToAppleSaysSoWithTheWayOut() async throws {
        let ears = try ears()
        ears.listen(for: "da")
        let window = await shown(ears)
        XCTAssertTrue(texts(in: window).contains(HearingWords.throughApple("Danish")))
        XCTAssertTrue(texts(in: window).contains("Open Dictation settings"))
        XCTAssertFalse(texts(in: window).contains(HearingWords.onThisMac))
        ears.openSettings()
        XCTAssertEqual(openedSettings, 1)
        XCTAssertNil(ears.problem)
        opensSettings = false
        ears.openSettings()
        XCTAssertTrue(texts(in: window).contains("System Settings did not open. Go to Keyboard there, and then to Dictation."))
    }

    func testALanguageThatIsGoneIsSaid() async throws {
        EarChoice(language: "xq").save(in: try settings())
        let window = await shown(try ears())
        XCTAssertTrue(texts(in: window).contains(HearingWords.notAtAll("xq")))
    }

    func testWords() async throws {
        XCTAssertEqual(HearingWords.item(Made.airPods), "AirPods Pro, takes a second to start")
        XCTAssertEqual(HearingWords.item(Made.builtIn), "MacBook Pro Microphone")
        XCTAssertEqual(HearingWords.automaticMicrophone(Made.airPods), "Automatic (AirPods Pro, takes a second to start)")
        XCTAssertEqual(HearingWords.automaticMicrophone(nil), "Automatic")
        let ears = try ears()
        ears.look()
        await ears.settle()
        XCTAssertEqual(HearingWords.automaticLanguage(ears), "Automatic (English)")
        ears.listen(with: Made.studio.id)
        made.disconnect(Made.studio)
        ears.look()
        await ears.settle()
        XCTAssertEqual(HearingWords.missing(ears), "Not connected. Until it is, Wisp listens with MacBook Pro Microphone.")
        for microphone in [Made.builtIn, Made.airPods] { made.disconnect(microphone) }
        ears.look()
        await ears.settle()
        XCTAssertEqual(HearingWords.missing(ears), "Not connected.")
    }

    /// Nothing asks for it, and the sound must not go anywhere for a panel that is only opened.
    func testTheSectionIsBehindMore() async throws {
        let app = try listeningApp()
        app.isPanelOpen = true
        let window = panel(app)
        XCTAssertFalse(texts(in: window).contains("Your voice stays on this Mac."))
        app.isShowingMore = true
        XCTAssertTrue(texts(in: window).contains("Your voice stays on this Mac."))
        app.isPanelOpen = false
        await app.shutdown()
    }

    // MARK: - The menus, which are never opened here

    /// "✓" is the tick, "#" a heading and "-" a line.
    @available(macOS 14.4, *)
    private func lines(_ items: some View) -> [String] {
        let menu = NSHostingMenu(rootView: items)
        menu.update()
        return menu.items.filter { !$0.isHidden }.map { $0.isSeparatorItem ? "-" : ($0.isSectionHeader ? "#" : $0.state == .on ? "✓" : "") + $0.title }
    }

    @available(macOS 14.4, *)
    private func choose(_ title: String, in items: some View) async throws {
        let menu = NSHostingMenu(rootView: items)
        menu.update()
        let item = try XCTUnwrap(menu.items.first { $0.title == title }, "\(title) is not in the menu")
        // `performActionForItem` can be late on a busy Mac.
        XCTAssertTrue(NSApplication.shared.sendAction(try XCTUnwrap(item.action), to: item.target, from: item), title)
        try await Task.sleep(for: .milliseconds(50))
    }

    func testTheMenusSayWhatStartsLateAndWhatGoesToApple() async throws {
        guard #available(macOS 14.4, *) else { throw XCTSkip("Needs macOS 14.4") }
        let ears = try ears()
        XCTAssertEqual(lines(MicrophoneItems(ears: ears)), ["✓Automatic"], "nobody has looked yet")
        XCTAssertEqual(lines(LanguageItems(ears: ears)), ["✓Automatic"])
        ears.look()
        await ears.settle()
        let microphones = ["-", "MacBook Pro Microphone", "AirPods Pro, takes a second to start"]
        XCTAssertEqual(lines(MicrophoneItems(ears: ears)), ["✓Automatic (MacBook Pro Microphone)"] + microphones + ["Studio Mic"])
        let apples = ["Arabic", "Cantonese", "Chinese (China mainland)", "Danish", "German"]
        XCTAssertEqual(lines(LanguageItems(ears: ears)).prefix(10), ["✓Automatic (English)", "-", "English", "-", "#Goes to Apple"] + apples)

        try await choose("Studio Mic", in: MicrophoneItems(ears: ears))
        try await choose("Danish", in: LanguageItems(ears: ears))
        let chosen = EarChoice(microphone: .init(id: "studio", name: "Studio Mic"), language: "da")
        try await eventually("both were taken") { ears.choice == chosen }
        made.disconnect(Made.studio)
        ears.look()
        await ears.settle()
        XCTAssertEqual(lines(MicrophoneItems(ears: ears)), ["Automatic (MacBook Pro Microphone)"] + microphones + ["✓Studio Mic, not connected"])
        XCTAssertEqual(lines(LanguageItems(ears: ears)).filter { $0.hasPrefix("✓") }, ["✓Danish"])
        try await choose("Danish", in: LanguageItems(ears: ears))
        XCTAssertEqual(ears.choice.language, "da", "choosing it again keeps it")
        try await choose("Automatic", in: LanguageItems(ears: ears))
        try await choose("Automatic (MacBook Pro Microphone)", in: MicrophoneItems(ears: ears))
        try await eventually("both go by the Mac again") { ears.choice == EarChoice() }
    }

    // MARK: - Pictures

    func testRenderEveryState() async throws {
        guard let path = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        let folder = URL(filePath: path)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let long = InputMicrophone(id: "long", name: "Universal Audio Volt 476P Studio Interface, Input 1 and 2")
        made.connect(long)
        let scenes: [(name: String, microphone: String?, language: String?, isGone: Bool)] = [
            ("automatic", nil, nil, false), ("chosen", Made.builtIn.id, "en", false), ("apple", Made.airPods.id, "da", false),
            ("apple-failed", nil, "de", false), ("long", long.id, "zh-CN", false), ("gone", Made.studio.id, nil, true),
            ("gone-long", long.id, "da", true), ("no-language", nil, "xq", false),
        ]
        choosy.ways["zh-CN"] = .throughApple(Locale(identifier: "zh-CN"))
        for scene in scenes {
            let ears = try ears()
            ears.look()
            await ears.settle()
            ears.listen(with: scene.microphone)
            ears.listen(for: scene.language)
            let gone = ears.microphones.first { $0.id == scene.microphone }
            if scene.isGone, let gone { made.disconnect(gone) }
            if scene.name.hasSuffix("failed") {
                opensSettings = false
                ears.openSettings()
            }
            try save(await shown(ears), to: folder.appending(path: "hearing-\(scene.name).png"))
            if scene.isGone, let gone { made.connect(gone) }
        }
        EarChoice().save(in: try settings())
        let app = try listeningApp()
        app.getReady()
        app.isPanelOpen = true
        app.isShowingMore = true
        try save(panel(app, .darkAqua), to: folder.appending(path: "hearing-panel.png"))
        app.isPanelOpen = false
        await app.shutdown()
    }

    private func save(_ window: NSWindow, to file: URL) throws {
        try XCTUnwrap(try bitmap(of: window).representation(using: .png, properties: [:])).write(to: file)
    }
}
