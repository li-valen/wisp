/// A text of several lines for a chat, where Return sends. The lines inside of it begin with the key that only starts a new one there, so it arrives as one
/// message, or stays in the box as one draft. Only a Return at its very end is what it always was.
///
/// Until the text is typed, a sign stands for that key that no text of Claude's can have in it: `HandLine` refuses it, and `InputPlanner` knows it.
enum ChatLines {
    private static let shift: Character = "\u{1E}", option: Character = "\u{1F}"

    /// The key that a sign stands for. Nil for every other one.
    static func key(for sign: Character) -> KeyChord? {
        switch sign {
        case shift: KeyChord(.named(.enter), .shift)
        case option: KeyChord(.named(.enter), .option)
        default: nil
        }
    }

    /// Apple's own app has Option+Return for it.
    fileprivate static func hasOwnKey(_ context: ActionContext) -> Bool { context.app?.bundleID == "com.apple.MobileSMS" }

    fileprivate static func holding(_ text: String, in context: ActionContext) -> String {
        guard let end = text.indices.last, text[..<end].contains(where: \.isNewline) else { return text }
        let sign = hasOwnKey(context) ? option : shift
        return String(text[..<end].map { $0.isNewline ? sign : $0 }) + String(text[end])
    }
}

extension HandCommand {
    /// The text that it writes, as somebody would read it. Nil if it writes none. Never logged.
    public var writes: String? {
        guard case let .type(text, _) = self else { return nil }
        return String(text.map { ChatLines.key(for: $0) == nil ? $0 : "\n" })
    }
}

extension HandStep {
    /// The same as it is typed there. `context` is what has the focus. In the field for the recipient Return takes over a name, as ever.
    func holdingLines(in context: ActionContext) -> HandStep {
        guard RiskJudge.takesMessages(context), !RiskJudge.isRecipient(context) else { return self }
        switch command {
        case let .type(text, target): return HandStep(.type(text: ChatLines.holding(text, in: context), into: target), risk: risk, isSafe: isSafe)
        // Claude writes that as well, and means the same.
        case .key(KeyChord(.named(.enter), .shift), let times) where ChatLines.hasOwnKey(context):
            return HandStep(.key(KeyChord(.named(.enter), .option), times: times), risk: risk, isSafe: isSafe)
        case .key, .click, .open, .scroll, .drag, .wait, .menu, .focus, .done: return self
        }
    }
}
