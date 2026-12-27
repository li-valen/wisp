import Foundation

/// How often the person was told to turn something on, for each browser. Kept by the app, so that nobody hears the same thing twice. It only
/// counts once the answer with it was heard: before that it may be stopped, or never arrive.
public final class SettingsTold: @unchecked Sendable {  // everything that changes is behind the lock
    private let load: @Sendable (String) -> Int
    private let save: @Sendable (String, Int) -> Void
    private let lock = NSLock()
    /// What Claude was given to say in this answer.
    private var offered: [String: Int] = [:]

    public init(count: @escaping @Sendable (String) -> Int, note: @escaping @Sendable (String, Int) -> Void) { (load, save) = (count, note) }

    /// Remembers nothing.
    public static var never: SettingsTold { SettingsTold(count: { _ in 0 }, note: { _, _ in }) }

    func count(_ key: String) -> Int { load(key) }
    func offer(_ key: String, _ count: Int) { lock.withLock { offered[key] = count } }
    func forget(_ key: String) {
        lock.withLock { offered[key] = nil }
        if load(key) != 0 { save(key, 0) }
    }

    func answerBegins() { lock.withLock { offered = [:] } }
    func answerWasHeard() {
        let heard = lock.withLock {
            defer { offered = [:] }
            return offered
        }
        heard.forEach { save($0, $1) }
    }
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

    /// Never more than one thing to do, the same one all through an answer, and each only once: after that, Claude gets by without the code.
    func remark() -> String {
        let steps = steps, key = Self.key(trouble, bundleID), number = told.count(key)
        guard !steps.isEmpty else { return "The code of the page can't be read: \(reason). \(Self.goOn)" }
        guard number < steps.count else {
            return """
            The code of the page can't be read: \(reason). They were told how to turn it on, so say in a few words that you can't see the code, \
            and nothing about how to change that unless they ask. \(Self.goOn)
            """
        }
        told.offer(key, number + 1)
        return """
        The code of the page can't be read: \(reason). Tell them first, in one sentence, what to do, and nothing more about it: \(steps[number]) \
        \(Self.goOn)
        """
    }

    /// The code was read. Should it be turned off again, they may hear about it again.
    static func hasWorked(for bundleID: String, _ told: SettingsTold) {
        [PageTrouble.settingOff, .notAllowed].forEach { told.forget(key($0, bundleID)) }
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
        case .unanswered, .notAsked, .refused, .tookTooLong, .otherPage, .noScripts, .failed: return []
        }
    }

    private var reason: String {
        switch trouble {
        case .settingOff: return "\(app) does not allow it yet"
        case .notAllowed: return "macOS does not let Wisp ask \(app)"
        case .unanswered: return "macOS is asking them whether Wisp may use \(app), and they have not answered yet"
        case .notAsked: return "macOS first has to ask them whether Wisp may use \(app), and it can't in the middle of a task. They can ask again after it"
        case .refused: return "\(app) lets nobody into this page"
        case .tookTooLong: return "the page did not answer, perhaps because it shows a message that waits for a click"
        case .otherPage: return "another window of \(app) answered"
        case .noScripts: return "\(app) lets no other app ask for it"
        case let .failed(code): return "\(app) answered with error \(code)"
        }
    }
}
