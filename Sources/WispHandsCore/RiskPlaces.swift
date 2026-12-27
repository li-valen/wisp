// Where a step happens, as far as `RiskJudge` has to know: a chat, a mail, a terminal, or a field to search in.

extension RiskJudge {
    /// Whether Return sends what is written here to somebody.
    static func takesMessages(_ context: ActionContext) -> Bool {
        guard context.kind?.isText ?? true, !isSearch(context) else { return false }
        if isChatApp(context) { return true }
        guard !isMail(context) else { return false }
        // On a page only the box for the message, because the same page can hold a form.
        return context.kind == .area && (isWebChat(context) || isMessageField(context.name))
    }

    static func isChat(_ context: ActionContext) -> Bool {
        (isChatApp(context) || isWebChat(context)) && !isSearch(context)
    }

    static func isChatApp(_ context: ActionContext) -> Bool {
        isApp(context, RiskWords.chats, orID: "com.apple.MobileSMS")
    }

    private static func isWebChat(_ context: ActionContext) -> Bool { isPage(context, of: RiskWords.webChats) }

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
    static func isMail(_ context: ActionContext) -> Bool { isMailApp(context) || isPage(context, of: RiskWords.webMails) }

    /// Command+Return. On a page it hands in what is written in nearly every service.
    static func sendsWithCommand(in context: ActionContext) -> Bool {
        if isMail(context) || isChat(context) { return true }
        return isBrowser(context) && context.kind == .area && !isPage(context, of: RiskWords.webEditors)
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

    private static func isBrowser(_ context: ActionContext) -> Bool { isApp(context, RiskWords.browsers, orID: "com.apple.Safari") }

    /// By the title of the window, because a page has no app of its own. The page chooses its title, so this is a guess like every name on
    /// the screen, and Claude's own mark counts whatever it says.
    private static func isPage(_ context: ActionContext, of services: [RiskText]) -> Bool {
        guard isBrowser(context), let window = context.app?.window else { return false }
        return RiskText(window).hasPhrase(of: services)
    }

    /// Apple's apps have another name in every language, so their bundle id is looked at as well.
    private static func isApp(_ context: ActionContext, _ names: Set<String>, orID id: String) -> Bool {
        guard let app = context.app else { return false }
        return app.bundleID == id || RiskText(app.name).hasWord(of: names)
    }
}
