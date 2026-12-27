import WispCore

/// What the person saw before Wisp brought an app forward early. "Open Notes and write down what this page says" is about something that may
/// lie behind Notes by the time the pictures are taken, so it goes along as a picture of its own, after the others.
struct CoveredScreen: Equatable, Sendable {
    /// The screen with the pointer, as it was right before that.
    let picture: ScreenImage
    /// The web page that was in front then.
    let page: PageAhead?

    /// In English, a request without any of these has nothing to do with what was there. A picture costs time, so it is left out then.
    private static let references: Set<String> = [
        "this", "that", "these", "those", "it", "its", "them", "here", "there", "above", "below", "current", "same", "selected", "selection",
        "page", "screen", "window", "tab", "site", "article", "document", "pdf", "slide", "video", "picture", "image", "photo", "chart", "table", "mail",
        "email", "message", "text", "code", "error", "what", "whats", "which", "where", "who", "see", "seeing", "looking", "reading", "im", "summary", "summarize",
    ]

    init(_ screen: CapturedScreen, with page: PageAhead? = nil, behind app: String) {
        let label = "What was on this screen before \(app) came to the front for this request. Places and draw lines never count in this picture"
        picture = ScreenImage(jpeg: screen.image.jpeg, label: label, size: screen.image.size)
        self.page = page
    }

    /// Whether a question can be about it. When in doubt it can.
    static func isMeant(in question: String, language: String) -> Bool {
        guard language == "en" else { return true }
        let words = question.lowercased().filter { $0 != "'" && $0 != "\u{2019}" }.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return !references.isDisjoint(with: words)
    }
}
