// Where a step happens, as far as `RiskJudge` has to know: a chat, a mail, a terminal, or a field to search in.

extension RiskJudge {
    /// Whether Return sends what is written here to somebody.
    static func takesMessages(_ context: ActionContext) -> Bool {
        guard context.kind?.isText ?? true, !isSearch(context) else { return false }
        if isChatApp(context) { return true }
        guard !isMailApp(context) else { return false }
        // On a page only the box for the message, because the same page can hold a form. Without a kind nobody knows what it is.
        guard let kind = context.kind, kind != .area else { return isWebChat(context) || context.kind == .area && isMessageField(context.name) }
        // Safari calls that box a field of one line if the page does not say that it takes several, as WhatsApp does not.
        return isMessageField(context.name) || isWebChat(context) && RiskText(context.name).begins(with: RiskWords.message)
    }

    static func isChat(_ context: ActionContext) -> Bool {
        (isChatApp(context) || isWebChat(context)) && !isSearch(context)
    }

    static func isChatApp(_ context: ActionContext) -> Bool {
        isApp(context, RiskWords.chats, orID: "com.apple.MobileSMS")
    }

    private static func isWebChat(_ context: ActionContext) -> Bool { service(of: context) == .chat }

    /// "Message #general" and "Type a message", but not "Message" in a contact form or "Message Body" in a mail.
    private static func isMessageField(_ name: String) -> Bool {
        let name = RiskText(name)
        if name.begins(with: RiskWords.messageFields) { return true }
        return name.count > 1 && name.begins(with: RiskWords.message) && !name.hasAny(RiskWords.messageParts)
    }

    /// Whom a message goes to. Return takes over a name there and leads on.
    static func isRecipient(_ context: ActionContext) -> Bool {
        guard isChat(context), context.kind?.isText ?? true else { return false }
        return RiskText(context.name).isAny(of: RiskWords.recipients)
    }

    // MARK: - Mail

    static func isMailApp(_ context: ActionContext) -> Bool { isApp(context, RiskWords.mails, orID: "com.apple.mail") }
    static func isMail(_ context: ActionContext) -> Bool { isMailApp(context) || service(of: context) == .mail }

    /// Command+Return, or Control+Return. On a page it hands in what is written in nearly every service, from the line with the title as well.
    /// In the address bar it opens a tab.
    static func sendsWithCommand(in context: ActionContext) -> Bool {
        if isBrowser(context), isSearch(context) { return false }
        if isMail(context) || isChat(context) { return true }
        return isBrowser(context) && context.kind?.isText ?? true && service(of: context) != .editor
    }

    // MARK: - Terminals and search fields

    /// The window of a code editor counts too, while its built-in terminal has the focus: that is called "Terminal 1, zsh".
    /// In a chat other people choose the names, as in "Message to terminal-users".
    static func isTerminal(_ context: ActionContext) -> Bool {
        if isApp(context, RiskWords.terminals, orID: "com.apple.Terminal") { return true }
        guard !isChat(context), context.kind?.isText ?? true else { return false }
        return RiskText(context.name).firstWord == "terminal"
    }

    /// The address bar of a browser is one as well. In a chat only a name that begins like one: "Message to search-team" is
    /// no search field.
    static func isSearch(_ context: ActionContext) -> Bool {
        if context.kind == .search { return true }
        let name = RiskText(context.name)
        let isInChat = isChatApp(context) || isWebChat(context) || name.begins(with: RiskWords.message)
        return isInChat ? name.starts(with: RiskWords.search) : name.hasWord(startingWith: RiskWords.search)
    }

    // MARK: - Apps and pages

    static func isBrowser(_ context: ActionContext) -> Bool { isApp(context, RiskWords.browsers, orID: "com.apple.Safari") }

    static func isWebEditor(_ context: ActionContext) -> Bool { service(of: context) == .editor }

    private enum Service { case chat, mail, editor }

    /// By the title of the window, because a page has no app of its own. The page chooses its title, so this is a guess like every name on
    /// the screen, and Claude's own mark counts whatever it says.
    ///
    /// The name at the end counts first: "Slack onboarding - Google Docs" is a text, and "outlook (Channel) - Acme - Slack" a chat.
    private static func service(of context: ActionContext) -> Service? {
        guard isBrowser(context), let title = context.app?.window else { return nil }
        let (name, all) = (PageTitle.service(in: title), RiskText(title))
        if name.count <= longestService, name.begins(with: RiskWords.webEditors) || name.ends(with: RiskWords.webEditors) { return .editor }
        let isOwnMail = name.ends(with: RiskWords.mail) && PageTitle.hasAddress(title)
        if name.hasPhrase(of: RiskWords.webMails) || isOwnMail { return .mail }
        if all.hasPhrase(of: RiskWords.webChats) { return .chat }
        return all.hasPhrase(of: RiskWords.webMails) ? .mail : nil
    }

    /// "Online LaTeX Editor Overleaf". A longer part of a title is about something.
    private static let longestService = 4

    /// Apple's apps have another name in every language, so their bundle id is looked at as well.
    private static func isApp(_ context: ActionContext, _ names: Set<String>, orID id: String) -> Bool {
        guard let app = context.app else { return false }
        return app.bundleID == id || RiskText(app.name).hasWord(of: names)
    }
}

/// The title of a page, as in "Inbox (3) - anna@example.com - Gmail - Google Chrome – Anna".
private enum PageTitle {
    private static let separators: Set<Substring> = ["-", "–", "—", "|", "·", "•", "::"]

    /// The last part, without the name of the browser and what stands behind that.
    static func service(in title: String) -> RiskText {
        let parts = title.split(whereSeparator: \.isWhitespace).split(whereSeparator: separators.contains)
            .map { RiskText($0.joined(separator: " ")) }
        let end = parts.lastIndex { $0.hasWord(of: RiskWords.browsers) } ?? 0
        return parts.prefix(end > 0 ? end : parts.count).last ?? RiskText("")
    }

    static func hasAddress(_ title: String) -> Bool {
        title.split(whereSeparator: \.isWhitespace).contains { word in
            word.split(separator: "@").count == 2 && word.split(separator: "@")[1].contains(".")
        }
    }
}
