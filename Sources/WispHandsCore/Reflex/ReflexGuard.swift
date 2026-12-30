import CoreGraphics

/// Whether a reflex may go on in a window, and where in it it must not click. It goes by the controls and by the words that stand there, before the first click
/// and again and again while it runs. Pure, so that every rule has a test.
public enum ReflexGuard {
    /// Around whatever is out of bounds, in points.
    static let margin = 6.0

    /// Why there must be no program at all, however harmless it is.
    /// - Parameter words: Whatever else is known to stand there.
    public static func refusal(in list: ElementList, words: [String] = [], area: CGRect? = nil) -> ReflexRefusal? {
        let there = list.elements.filter { area?.intersects($0.frame) ?? true }
        let all = [list.app?.window ?? ""] + there.map(\.name) + words
        if all.contains(where: isHumanCheck) { return .human }
        if isSale(all) { return .queue }
        if there.contains(where: { risk(of: $0, in: list.app) == .pay }) { return .pays }
        return nil
    }

    /// Everything that sends, deletes, hands in, agrees or signs in, and password fields, a little larger than they are. In Quartz points.
    public static func outOfBounds(in list: ElementList) -> [CGRect] {
        list.elements.filter { element in
            element.kind == .password || risk(of: element, in: list.app) != nil || pressable.contains(element.kind) && (signsIn(element.name) || commits(element.name))
        }.map { $0.frame.insetBy(dx: -margin, dy: -margin) }
    }

    /// For something that is about to be clicked because of its words, or where words were found in the picture.
    public static func refusal(ofPressing words: String, in app: FrontApp?) -> ReflexRefusal? {
        if isHumanCheck(words) { return .human }
        let context = ActionContext(app: app, kind: .button, name: words)
        if let risk = RiskJudge.risk(of: HandStep(.click(.pixel(PicturePixel(x: 0, y: 0)))), in: context, typed: "") { return .risky(risk) }
        return signsIn(words) || commits(words) ? .risky(nil) : nil
    }

    /// For a key that goes to whatever has the focus.
    /// - Parameter hasTyped: Whether the program has typed something there.
    static func refusal(ofPressing chord: KeyChord, in context: ActionContext, hasTyped: Bool) -> ReflexRefusal? {
        if context.kind == .password { return .risky(nil) }
        let context = context.after(fillingIn: false, typing: hasTyped)
        return RiskJudge.risk(of: HandStep(.key(chord)), in: context, typed: "").map(ReflexRefusal.risky)
    }

    private static let pressable: Set<ElementKind> = [.button, .link, .item, .popup]

    private static func risk(of element: ScreenElement, in app: FrontApp?) -> Risk? {
        guard pressable.contains(element.kind) else { return nil }
        let context = ActionContext(app: app, kind: element.kind, name: element.name)
        return RiskJudge.risk(of: HandStep(.click(.element(element.id))), in: context, typed: "")
    }

    // MARK: - Words

    private static func phrases(_ all: [String]) -> [RiskText] { all.map { RiskText($0) } }

    private static let human = phrases([
        "captcha", "recaptcha", "hcaptcha", "not a robot", "not a bot", "are you human", "you are a human", "i am a human", "slide to verify",
        "characters you see in this image", "characters you see below", "i am human", "you are human", "you re human", "security check", "are you a robot", "human verification", "select all images", "select all squares",
        "kein roboter", "bin ein mensch", "sicherheitsuberprufung", "pas un robot", "etes humain", "verification de securite", "no soy un robot", "eres humano",
        "non sono un robot", "nao sou um robo", "人机验证", "安全验证", "我不是机器人", "ロボットではありません", "로봇이 아닙니다",
    ])
    private static let sale = phrases([
        "waiting room", "queue number", "your place in line", "place in the queue", "you are in the queue", "in line", "on sale", "sale starts", "presale", "drop starts", "tickets left", "tickets",
        "warteraum", "warteschlange", "vorverkauf", "file d attente", "billets", "sala de espera", "entradas", "排队", "抢购",
    ])
    private static let signing = phrases([
        "sign in", "log in", "login", "sign up", "create account", "continue with google", "continue with apple", "continue with facebook", "continue with microsoft", "change password", "reset password",
        "delete account", "anmelden", "einloggen", "registrieren", "se connecter", "s inscrire", "iniciar sesion", "registrarse", "accedi", "entrar", "登录", "注册", "ログイン", "로그인",
    ])

    /// A single step asks the person before some of these, or can be taken back. A program presses them in passing, and nobody has asked it to.
    private static let committing = phrases([
        "add to cart", "add to basket", "add to bag", "checkout", "check out", "place bet", "bet now", "continue as",
        "authorize", "authorise", "i agree", "agree and continue", "accept all", "accept and continue", "accept terms", "accept cookies", "delete", "remove",
        "in den warenkorb", "zur kasse", "alle akzeptieren", "zustimmen", "loschen", "entfernen", "ajouter au panier", "tout accepter", "supprimer",
        "anadir al carrito", "agregar al carrito", "aceptar todo", "eliminar", "加入购物车", "结算", "同意", "删除",
    ])

    static func commits(_ name: String) -> Bool { RiskText(name).hasPhrase(of: committing) }

    /// Whether it is something that asks whether somebody is human.
    public static func checksForHumans(_ name: String) -> Bool { isHumanCheck(name) }

    static func isHumanCheck(_ text: String) -> Bool {
        let text = RiskText(text)
        return text.hasPhrase(of: human) || text.hasWord(startingWith: phrases(["captcha", "recaptcha", "hcaptcha"]))
    }

    static func signsIn(_ name: String) -> Bool { RiskText(name).hasPhrase(of: signing) }

    /// Something to buy that others want as well: words of a sale or a queue, and a price or a button that buys.
    private static func isSale(_ texts: [String]) -> Bool {
        guard texts.contains(where: { RiskText($0).hasPhrase(of: sale) }) else { return false }
        return texts.contains { text in
            text.unicodeScalars.contains { $0.properties.generalCategory == .currencySymbol } || RiskText(text).hasAny(RiskWords.pay)
        }
    }
}
