import AppKit
import WispCanvas
import WispCore
import WispEars
import WispDoor
import WispHandsCore
import WispMath

@main
@MainActor
enum WispApp {
    // NSApplication keeps only a weak reference to its delegate.
    private static let delegate = AppDelegate()

    static func main() {
        if CommandLine.arguments.contains("--self-test") {
            exit(SelfTest.run() ? EXIT_SUCCESS : EXIT_FAILURE)
        }
        if let command = DoorCommand(CommandLine.arguments) { exit(command.run(version: SelfTest.version)) }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let state = AppState(connector: Connector(offersPlan: BuildKind.main.offersPlan), senses: .live)
    private var statusItem: StatusItem?
    private var shelfWindow: ShelfWindow?
    private var diaryWindow: DiaryWindow?
    private var isQuitting = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        state.start()
        // Loads the fonts of boards in the background, or the first one would wait some 30 ms for them.
        Task { await SheetLayout.warmUp() }
        statusItem = StatusItem(state: state)
        shelfWindow = ShelfWindow(state: state) { [weak self] in self?.statusItem?.hidePanel() }
        diaryWindow = DiaryWindow(state: state) { [weak self] in self?.statusItem?.hidePanel() } onAsk: { [weak self] in self?.statusItem?.showPanel() }
    }

    /// Opening Wisp again while it runs shows the panel, which helps when the menu bar has no room for the icon.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        statusItem?.showPanel()
        return false
    }

    /// Claude Code runs as a process of its own, so quitting waits until it is gone. That takes about a second at most. Only
    /// call `terminate` from an event: AppKit waits inside that call, so a task or queue block would block this one.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !isQuitting else { return .terminateLater }
        isQuitting = true
        statusItem?.hidePanel()  // its buttons could start something new
        shelfWindow?.hide()
        diaryWindow?.hide()
        Task {
            await state.shutdown()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

/// `Wisp --self-test`: checks a built app without network, permission prompts, the Keychain or windows.
enum SelfTest {
    /// Shaped like a key so that the request can be built. It belongs to no account and is never sent.
    private static let placeholderKey = "sk-ant-self-test"
    private static let bundleID = "com.valen.wisp"
    private static let apiAddress = "https://api.anthropic.com/v1/messages"
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"

    /// Prints OK, or every problem found, and returns whether the app passed.
    static func run() -> Bool {
        let problems = bundleProblems(.main) + resourceProblems(.main) + voiceProblems()
            + ClaudeModel.allCases.flatMap(requestProblems) + planProblems() + replyProblems() + drawingProblems()
            + stepProblems() + ShelfCheck.problems()
        guard problems.isEmpty else {
            let report = problems.map { "self-test: \($0)\n" }.joined()
            FileHandle.standardError.write(Data(report.utf8))
            return false
        }
        print("OK")
        return true
    }

    private static func bundleProblems(_ bundle: Bundle) -> [String] {
        guard bundle.bundleIdentifier == bundleID else {
            return ["the bundle id is \(bundle.bundleIdentifier ?? "missing"), not \(bundleID); run the one inside Wisp.app"]
        }
        // macOS ends an app that uses the microphone or speech recognition without its usage text.
        let required = ["CFBundleShortVersionString", "NSMicrophoneUsageDescription", "NSSpeechRecognitionUsageDescription"]
        let missing = required.filter { (bundle.object(forInfoDictionaryKey: $0) as? String ?? "").isEmpty }
        // Without the second one, macOS tells an app that is only in English that the user's language is English, too.
        let switches = ["LSUIElement", "CFBundleAllowMixedLocalizations"]
        let off = switches.filter { bundle.object(forInfoDictionaryKey: $0) as? Bool != true }
        return missing.map { "Info.plist has no \($0)" } + off.map { "\($0) is not true" }
    }

    private static func resourceProblems(_ bundle: Bundle) -> [String] {
        let icon = bundle.object(forInfoDictionaryKey: "CFBundleIconFile") as? String ?? "AppIcon"
        let files = [(icon, "icns"), ("LICENSE", nil), ("VOICE-LICENSES", "txt"), ("THIRD_PARTY", "md")] as [(String, String?)] + Cue.ownFiles.map { ($0.rawValue, "wav") }
        return files
            .filter { bundle.url(forResource: $0.0, withExtension: $0.1) == nil }
            .map { "the resource \($0.0) is missing" }
    }

    /// The lists of files to fetch are written by scripts, so they are read here before anybody needs them.
    private static func voiceProblems() -> [String] {
        do {
            let isEmpty = try VoiceFileList.parse(VoiceFileList.text).isEmpty || ParakeetKind.allCases.contains { try EarFileList.of($0).parse().isEmpty }
            return isEmpty ? ["a list of files to fetch is empty"] : []
        } catch {
            return [error.localizedDescription]
        }
    }

    private static func requestProblems(_ model: ClaudeModel) -> [String] {
        let screen = ScreenImage(jpeg: Data([0xFF, 0xD8]), label: "Self-test", size: PixelSize(width: 1600, height: 1000))
        do {
            let request = try ClaudeRequestBuilder.urlRequest(
                apiKey: placeholderKey, model: model, system: VoicePrompt.system(isDrawing: true),
                history: [Exchange(user: "Hello", assistant: "Hi")], images: [screen], prompt: "Where is Save?"
            )
            let body = try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any]
            let isValid = request.url?.absoluteString == apiAddress
                && request.httpMethod == "POST"
                && request.value(forHTTPHeaderField: "x-api-key") == placeholderKey
                && body?["model"] as? String == model.rawValue
                && body?["stream"] as? Bool == true
                && (body?["messages"] as? [Any])?.count == 3
            return isValid ? [] : ["the request for \(model.rawValue) is not what the API expects"]
        } catch {
            return ["the request for \(model.rawValue) could not be built: \(error.localizedDescription)"]
        }
    }

    /// Builds what Claude Code would be given, without starting it.
    private static func planProblems() -> [String] {
        let screen = ScreenImage(jpeg: Data([0xFF, 0xD8]), label: "Self-test", size: PixelSize(width: 1600, height: 1000))
        do {
            let line = try PlanInput.turn(images: [screen], prompt: "Where is Save?")
            let turn = try JSONSerialization.jsonObject(with: line) as? [String: Any]
            let content = (turn?["message"] as? [String: Any])?["content"] as? [Any]
            let environment = PlanSetup.standard.environment(inheriting: ["ANTHROPIC_API_KEY": placeholderKey])
            let isValid = content?.count == 3 && environment["ANTHROPIC_API_KEY"] == nil
            return isValid ? [] : ["the question for the Claude plan is not what Claude Code expects"]
        } catch {
            return ["the question for the Claude plan could not be built: \(error.localizedDescription)"]
        }
    }

    private static func replyProblems() -> [String] {
        let reply = PointTagParser.parse("It is up here. [POINT:800,500:Save]")
        let center = CoordinateMapper.globalPoint(
            x: reply.target?.x ?? 0, y: reply.target?.y ?? 0,
            image: PixelSize(width: 1600, height: 1000), displayFrame: CGRect(x: 0, y: 0, width: 800, height: 500)
        )
        let isRight = reply.spoken == "It is up here." && reply.target?.label == "Save"
            && abs(center.x - 400) < 1 && abs(center.y - 250) < 1
        return isRight ? [] : ["a sample reply was not split into speech and a place on the screen"]
    }

    /// Reads the example that Claude is given back into steps. Nothing is done.
    private static func stepProblems() -> [String] {
        var splitter = HandsSplitter()
        let pieces = splitter.feed(HandsPrompt.instructions(asksBeforeRisky: true) + "\n") + splitter.finish()
        let isDone = pieces.contains { if case let .step(step) = $0, case .done = step.command { true } else { false } }
        let words = pieces.compactMap { if case let .text(text) = $0 { text } else { nil } }.joined()
        return isDone && words.contains("Sure, one shopping list.") ? [] : ["the steps that Claude is taught cannot be read"]
    }

    /// Splits a small answer and lays its board out, without a window.
    private static func drawingProblems() -> [String] {
        var splitter = AnswerSplitter()
        let pieces = splitter.feed("@board flow \"Steps\"\n@node a \"One\" start\nFirst this. @node b \"Two\"\n@edge a b\n")
            + splitter.finish()
        let words = pieces.compactMap { if case let .speech(text) = $0 { text } else { nil } }.joined()
        let board = pieces.reduce(Board()) { if case let .draw(command) = $1 { $0.applying(command) } else { $0 } }
        // SwiftMath looks for its font in the bundle that build.sh copies. Without it, math is shown as plain text.
        guard !MathRenderer.drawing("T^2 = T", size: 20, color: .black).isPlain else { return ["the math font is missing"] }
        let laidOut = BoardLayout.layout(board, in: CGSize(width: 700, height: 500))
        let isRight = words.trimmingCharacters(in: .whitespacesAndNewlines) == "First this."
            && laidOut.nodes.count == 2 && laidOut.edges.count == 1
        return isRight ? [] : ["a sample drawing was not split from the speech and laid out"]
    }
}
