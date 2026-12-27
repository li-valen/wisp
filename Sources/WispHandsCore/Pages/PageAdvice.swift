/// How often the person was told to turn something on, for each browser. Kept by the app, so that nobody hears the same thing twice.
public struct SettingsTold: Sendable {
    let count: @Sendable (String) -> Int
    let note: @Sendable (String, Int) -> Void

    public init(count: @escaping @Sendable (String) -> Int, note: @escaping @Sendable (String, Int) -> Void) { (self.count, self.note) = (count, note) }

    /// Remembers nothing.
    public static let never = SettingsTold(count: { _ in 0 }, note: { _, _ in })
}

/// What Claude is told when the code of a page cannot be read, and what the person has to do about it.
struct PageAdvice {
    private let trouble: PageTrouble
    private let app: String
    private let bundleID: String
    private let told: SettingsTold

    init(on trouble: PageTrouble, app: String, bundleID: String, told: SettingsTold) {
        (self.trouble, self.app, self.bundleID, self.told) = (trouble, app, bundleID, told)
    }

    /// Notes what the person is told. Never more than one thing to do, and each only once: after that, Claude gets by without the code.
    func remark() -> String {
        let steps = steps, key = Self.key(trouble, bundleID), number = told.count(key)
        guard !steps.isEmpty else { return "The code of the page can't be read: \(reason). \(Self.goOn)" }
        guard number < steps.count else {
            return "The code of the page can't be read: \(reason). They know, so say nothing about it unless they ask. \(Self.goOn)"
        }
        told.note(key, number + 1)
        return """
        The code of the page can't be read: \(reason). Tell them first, in one sentence, what to do, and nothing more about it: \(steps[number]) \
        \(Self.goOn)
        """
    }

    /// The code was read. Should it be turned off again, they may hear about it again.
    static func hasWorked(for bundleID: String, _ told: SettingsTold) {
        for key in [key(.settingOff, bundleID), key(.notAllowed, bundleID)] where told.count(key) != 0 { told.note(key, 0) }
    }

    private static func key(_ trouble: PageTrouble, _ bundleID: String) -> String {
        "\(trouble == .notAllowed ? "permission" : "setting") for \(bundleID)"
    }

    private static let goOn = "Then answer as well as the text and the pictures allow, and say so if you are guessing."

    private var steps: [String] {
        switch trouble {
        case .notAllowed: return ["in System Settings, under Privacy & Security, Automation, turn on \(app) for Wisp."]
        case .settingOff where BrowserKind(bundleID: bundleID) == .safari:
            return [
                "in Safari's settings, under Advanced, turn on Show features for web developers, and then ask again.",
                "in Safari's settings, under Developer, turn on Allow JavaScript from Apple Events.",
            ]
        case .settingOff: return ["in \(app)'s menu View, under Developer, turn on Allow JavaScript from Apple Events."]
        case .unanswered, .refused, .tookTooLong, .otherPage, .noScripts, .failed: return []
        }
    }

    private var reason: String {
        switch trouble {
        case .settingOff: return "\(app) does not allow it yet"
        case .notAllowed: return "macOS does not let Wisp ask \(app)"
        case .unanswered: return "macOS is asking them whether Wisp may use \(app), and they have not answered yet"
        case .refused: return "\(app) lets nobody into this page"
        case .tookTooLong: return "the page did not answer, perhaps because it shows a message that waits for a click"
        case .otherPage: return "another window of \(app) answered"
        case .noScripts: return "\(app) lets no other app ask for it"
        case let .failed(code): return "\(app) answered with error \(code)"
        }
    }
}
