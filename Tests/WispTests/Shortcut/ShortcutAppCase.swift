import SwiftUI
import WispCore
import XCTest
@testable import Wisp

/// A whole Wisp with the made-up keyboard, and its panel in a window that is never shown.
@MainActor
class ShortcutAppCase: PlanTestCase {
    var fake = FakeKeyboard()
    var ears = ScriptedEars()
    var memory = Memory()

    override func setUp() async throws {
        StubAPI.reset()
        fake = FakeKeyboard()
        ears = ScriptedEars()
    }

    func settings() throws -> UserDefaults { try XCTUnwrap(UserDefaults(suiteName: folder.appending(path: "settings").path)) }

    func app(
        _ script: SpokenScript = SpokenScript(), permissions: PermissionReader = .allGranted, key: String? = "sk-ant-test", login: LoginItem? = nil,
        drawings: Drawings? = nil, others: OtherDesk? = nil
    ) throws -> AppState {
        let defaults = try settings()
        defaults.set(true, forKey: "hasTakenPicture")  // or the panel would first ask for that
        let connector = Connector(
            setup: try setup(), keyStore: KeyStore(read: { key }, save: { _ in }, delete: {}),
            client: ClaudeClient(session: StubAPI.session()), defaults: defaults, others: others
        )
        try connector.loadKey()
        connector.choose(others == nil ? .apiKey : .other)
        let picture = SyntheticScreen.blank(PixelSize(width: 100, height: 80))
        let frame = CGRect(x: 0, y: 0, width: 100, height: 80)
        ears = ScriptedEars(script)
        let app = AppState(connector: connector, senses: Senses(
            permissions: Permissions(defaults: defaults, reader: permissions), loginItem: login ?? LoginItem(),
            dictation: Dictation(ears: ears), speaker: Speaker(makeSynthesizer: { SilentSynthesizer() }),
            camera: Camera(
                find: { [Shot(displayFrame: frame, hidesWisp: true) { picture }] }, displayFrames: { [frame] }, pointer: { .zero }
            ),
            drawings: drawings ?? Drawings(), memory: memory, keyboard: fake.keyboard
        ), defaults: defaults)
        app.connectShortcut()
        return app
    }

    // MARK: The panel

    func panel(_ app: AppState, _ look: NSAppearance.Name = .aqua) -> NSWindow { window(PanelView(state: app, onClose: {}, onSizeChange: { _ in }), look) }

    /// AppKit's fields and menus only draw themselves in a window. This one stays off the screen.
    func window(_ view: some View, _ look: NSAppearance.Name = .aqua) -> NSWindow {
        let content = NSHostingView(rootView: view)
        content.sizingOptions = [.intrinsicContentSize]
        let window = NSWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: look)
        window.backgroundColor = .clear
        window.isOpaque = false
        window.contentView = content
        settle(window)
        return window
    }

    func settle(_ window: NSWindow) {
        for _ in 0..<3 {
            window.setContentSize(window.contentView?.fittingSize ?? .zero)
            window.contentView?.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        }
    }

    /// Also lets the main queue run, which an async test holds up otherwise.
    func rest(_ window: NSWindow) async throws {
        settle(window)
        try await Task.sleep(for: .milliseconds(50))
        settle(window)
    }

    func bitmap(of window: NSWindow) throws -> NSBitmapImageRep {
        let content = try XCTUnwrap(window.contentView)
        let size = content.bounds.size
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )?.retagging(with: .sRGB))
        bitmap.size = size
        content.cacheDisplay(in: content.bounds, to: bitmap)
        return bitmap
    }

    /// As VoiceOver presses it.
    func press(_ label: String, in window: NSWindow) {
        func find(_ element: Any, _ depth: Int = 0) -> NSObject? {
            guard depth < 40, let element = element as? NSObject else { return nil }
            func ask(_ name: String) -> Any? { element.responds(to: NSSelectorFromString(name)) ? element.value(forKey: name) : nil }
            let isButton = (ask("accessibilityRole") as? String) == "AXButton"
            if isButton, ask("accessibilityLabel") as? String == label || ask("accessibilityTitle") as? String == label { return element }
            return (ask("accessibilityChildren") as? [Any] ?? []).lazy.compactMap { find($0, depth + 1) }.first
        }
        _ = texts(in: window)  // the elements are only made when somebody asks for them
        guard let button = window.contentView.flatMap({ find($0) }) else { return XCTFail("there is no button \(label)") }
        button.perform(NSSelectorFromString("accessibilityPerformPress"))
    }

    /// Everything VoiceOver would read out in the panel: texts, labels, values and hints.
    func texts(in window: NSWindow) -> [String] {
        // SwiftUI makes these elements only once somebody asks for them. This is how VoiceOver does it.
        Self.setAssistance(true)
        defer { Self.setAssistance(false) }
        settle(window)
        return window.contentView.map { Self.texts(of: $0, depth: 0) } ?? []
    }

    private static func setAssistance(_ isOn: Bool) {
        let set = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        NSApplication.shared.perform(set, with: isOn as NSNumber, with: "AXEnhancedUserInterface")
    }

    /// SwiftUI's elements answer the methods without naming the protocol, so they are asked by name.
    private static func texts(of element: Any, depth: Int) -> [String] {
        guard depth < 40, let element = element as? NSObject else { return [] }
        func ask(_ name: String) -> Any? { element.responds(to: NSSelectorFromString(name)) ? element.value(forKey: name) : nil }
        let names = ["accessibilityLabel", "accessibilityValue", "accessibilityTitle", "accessibilityHelp", "accessibilityPlaceholderValue"]
        let own = names.compactMap { ask($0) as? String }.filter { !$0.isEmpty }
        return own + (ask("accessibilityChildren") as? [Any] ?? []).flatMap { texts(of: $0, depth: depth + 1) }
    }
}
