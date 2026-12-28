/// The words `RiskJudge` looks for, in English, German, French, Spanish and Chinese. RiskWords+More.swift adds those of eight more
/// languages for sending, paying and deleting. HANDS.md, section 5, says which.
enum RiskWords {
    static let pay = morePay + texts([
        "pay", "buy", "purchase", "place order", "order now", "submit order", "confirm order", "complete order",
        "donate", "send money", "transfer money", "send payment", "confirm payment", "make payment",
        "bezahlen", "jetzt zahlen", "kaufen", "kauf abschließen", "bestellen", "bestellung aufgeben",
        "bestellung abschicken", "spenden", "geld senden", "überweisen",
        "payer", "acheter", "passer commande", "valider commande", "confirmer commande", "finaliser achat",
        "faire don", "envoyer argent", "transférer argent", "effectuer virement",
        "pagar", "comprar", "realizar pedido", "hacer pedido", "confirmar pedido", "donar", "enviar dinero", "transferir dinero",
        "支付", "付款", "购买", "購買", "下单", "下單", "提交订单", "提交訂單", "捐款", "捐赠", "捐贈",
        "转账", "轉帳", "轉賬", "汇款", "匯款",
    ])

    /// To a channel or a calendar that costs nothing, so only together with a sign of money.
    static let subscribe = texts([
        "subscribe", "abonnieren", "abonner", "suscribirse", "suscribirme", "suscríbete", "订阅", "訂閱",
    ])
    static let money = texts([
        "pay", "price", "trial", "plan", "billed", "billing", "charged", "per month", "per year", "monthly", "yearly", "annually",
        "usd", "eur", "gbp", "chf", "euro", "euros", "dollars", "preis", "probeabo", "probezeit", "pro monat", "pro jahr", "monatlich",
        "jährlich", "prix", "essai", "par mois", "par an", "mensuel", "annuel", "precio", "prueba", "al mes", "al año", "mensual",
        "anual", "价格", "價格", "试用", "試用", "每月", "每年",
    ])

    static let send = moreSend + texts([
        "send", "publish", "share now",
        "senden", "absenden", "abschicken", "verschicken", "veröffentlichen", "posten", "twittern", "jetzt teilen",
        "envoyer", "publier", "tweeter", "partager maintenant",
        "enviar", "publicar", "tuitear", "compartir ahora",
        "发送", "發送", "傳送", "传送", "发布", "發佈", "發布", "发表", "發表", "发帖", "發文", "送出", "立即分享",
    ])

    /// These are nouns as well, see `RiskText.hasOrder`. French "poster" is left out: in English it is a picture.
    static let sendingOrders = texts(["post", "tweet"])
    static let joining: Set<String> = ["and", "then", "und", "et", "y"]

    static let eraseForGood = moreEraseForGood + texts([
        "erase", "empty trash", "empty bin", "papierkorb leeren", "papierkorb entleeren", "vider corbeille",
        "vaciar papelera", "抹掉", "清空废纸篓", "清倒废纸篓", "清空回收站", "清空垃圾桶", "清倒垃圾桶",
    ])

    /// Only with one of `forGood`, or in a dialog that cannot be undone.
    static let delete = moreDelete + texts([
        "delete", "remove", "löschen", "entfernen", "supprimer", "effacer", "retirer", "eliminar", "borrar", "suprimir",
        "删除", "刪除", "移除",
    ])

    static let forGood = moreForGood + texts([
        "permanently", "forever", "immediately", "endgültig", "dauerhaft", "permanent", "sofort", "unwiderruflich",
        "für immer", "définitivement", "immédiatement", "pour toujours", "permanentemente", "definitivamente",
        "inmediatamente", "para siempre", "永久", "彻底", "徹底", "立即", "永远", "永遠",
    ])

    static let submit = texts([
        "submit", "sign up", "signup", "register", "create account", "apply",
        "registrieren", "konto erstellen", "bewerben", "einreichen", "übermitteln",
        "soumettre", "inscrire", "créer compte", "postuler",
        "registrarse", "registrarme", "regístrate", "crear cuenta", "solicitar", "inscribirse",
        "提交", "注册", "註冊", "创建账户", "创建帐户", "建立帳號", "申请", "申請", "报名", "報名",
    ])

    // MARK: - Dialogs

    static let confirm = delete + texts(["ok", "好", "确定", "確定"])

    /// Say yes to whatever the dialog asks, so there its words count.
    static let goAhead = texts([
        "ok", "yes", "confirm", "continue", "proceed", "go ahead", "ja", "bestätigen", "fortfahren", "weiter", "oui", "confirmer", "continuer",
        "sí", "confirmar", "continuar", "aceptar", "好", "确定", "確定", "是", "确认", "確認", "继续", "繼續",
    ])

    /// Throws away what is there, if the dialog says that something gets lost. Whole phrases: "Don't Save" is not "Save".
    static let givesUp = texts([
        "replace", "don't save", "discard", "ersetzen", "nicht sichern", "nicht speichern", "verwerfen", "remplacer", "ne pas enregistrer",
        "reemplazar", "no guardar", "descartar", "替换", "取代", "不存储", "不儲存", "不保存", "放弃",
    ])
    static let getsLost = texts([
        "already exists", "will be lost", "be overwritten", "lose your changes", "lose any changes", "unsaved changes", "existiert bereits",
        "bereits vorhanden", "gehen verloren", "überschrieben", "existe déjà", "seront perdues", "seront perdus", "ya existe", "se perderán",
        "已存在", "已經存在", "会丢失", "將會遺失",
    ])

    /// Whole phrases: "You can undo this" says the opposite.
    static let cannotUndo = moreCannotUndo + texts([
        "can't be undone", "cannot be undone", "can not be undone", "can't undo", "cannot undo", "can not undo",
        "not be able to undo", "won't be able to undo", "unable to undo", "irreversible", "can't be reversed",
        "cannot be reversed", "can't be recovered", "cannot be recovered", "can't be restored", "cannot be restored",
        "nicht rückgängig", "nicht widerrufen", "nicht wiederhergestellt", "nicht wiederherstellen", "unwiderruflich",
        "irréversible", "pas annuler", "pas être annulé", "pas être annulée",
        "no se puede deshacer", "no se podrá deshacer", "no puedes deshacer", "no podrás deshacer",
        "无法撤销", "不能撤销", "不可撤销", "无法恢复", "不可恢复", "无法还原", "無法還原", "無法復原", "不可逆",
    ])

    /// Starts of words. A dialog with one of these and one of `forGood` says that something is deleted for good.
    static let deleting = texts([
        "delet", "remov", "eras", "lösch", "gelösch", "entfern", "supprim", "efface", "retir", "elimin", "borr", "suprim",
        "删除", "刪除", "移除", "抹掉",
    ])

    /// What waits some days before it is deleted for good can still be brought back.
    static let days = texts(["days", "tage", "tagen", "jours", "días", "天"])

    // MARK: - What only looks like a risk

    static let harmless = moreHarmless + texts([
        "send to back", "send backward", "send backwards", "enviar al fondo", "enviar atrás", "purchase history", "pay and transfer", "pay transfer",
        "no enviar", "no eliminar", "no borrar", "支付宝", "支付寶", "待付款", "已发送", "已發送", "已傳送", "已发布", "已發佈",
        "发布会", "发布时间", "发布日期", "取消订阅", "取消訂閱", "取消付款", "取消支付", "取消发送", "取消傳送", "不发送", "不删除",
    ])

    /// The word after one of these does not happen.
    static let negations = texts(["don't", "not", "undo", "cancel", "nicht", "pas"])

    /// A name that starts like this is the title of a page about it. Without accents, as the words of a `RiskText` are.
    static let titles: Set<String> = [
        "how", "where", "why", "what", "when", "ways", "wie", "wo", "warum", "comment", "pourquoi", "donde", "como",
    ]

    // MARK: - Fields and apps

    static let search = texts([
        "search", "suche", "suchleiste", "suchfeld", "recherche", "buscar", "búsqueda", "搜索", "搜尋", "搜寻",
    ])

    static let chats: Set<String> = [
        "messages", "slack", "whatsapp", "telegram", "discord", "signal", "teams", "messenger", "wechat", "微信", "line", "chat", "zoom",
        "kakaotalk", "element", "mattermost", "viber", "skype", "threema", "beeper", "zulip",
    ]
    static let mails: Set<String> = [
        "mail", "gmail", "outlook", "spark", "thunderbird", "airmail", "superhuman", "mimestream", "mailmate", "postbox",
    ]
    static let terminals: Set<String> = [
        "terminal", "iterm", "iterm2", "warp", "ghostty", "kitty", "alacritty", "wezterm", "hyper", "tabby",
    ]

    /// Pages have no app of their own, so there the title of the window says which service it is.
    static let browsers: Set<String> = [
        "safari", "chrome", "chromium", "firefox", "edge", "brave", "arc", "opera", "vivaldi", "orion", "duckduckgo", "zen", "comet",
        "dia",
    ]
    static let webChats = texts([
        "slack", "whatsapp", "messenger", "discord", "teams", "telegram", "google chat", "messages", "wechat", "instagram", "messaging",
        "mattermost", "zulip", "facebook",
    ])
    static let webMails = texts(["gmail", "outlook", "fastmail", "proton mail", "yahoo mail", "icloud mail", "webmail", "roundcube"])
    /// Gmail of a school or a company calls itself "Acme Mail", behind the address.
    static let mail = texts(["mail"])
    /// Return starts a new line there, whatever the document is about, and Command+Return makes a page break, runs a cell or builds it.
    static let webEditors = texts(["google docs", "google sheets", "google slides", "notion", "overleaf", "jupyter", "jupyterlab", "colab"])

    /// The whole name of the field that says whom a message goes to. Return takes over a name there.
    static let recipients = texts([
        "to", "recipient", "recipients", "an", "empfänger", "à", "destinataire", "destinataires", "para", "destinatario", "destinatarios",
        "收件人", "a", "aan", "宛先", "받는 사람", "кому", "do", "kime",
    ])
    /// How the field for a message is called in a chat. "Message" alone is a box in a contact form as well, where Return starts a new line.
    static let messageFields = texts([
        "type a message", "type your message", "type a new message", "write a message", "write your message", "send a message",
        "start a new message", "nachricht schreiben", "nachricht eingeben", "écrivez un message", "écrire un message", "escribe un mensaje",
        "escribir un mensaje", "输入消息", "发消息", "輸入訊息",
    ])
    static let message = texts(["message", "nachricht an", "mensaje a", "发送给"])
    static let messageParts = texts([
        "body", "text", "content", "subject", "optional", "required", "box", "area", "field", "title", "template", "settings",
    ])
    /// A click on one of these opens a draft in a mail app, and publishes what was typed below a post or an issue.
    static let publishing = texts([
        "reply", "comment", "add comment", "antworten", "kommentieren", "répondre", "commenter", "responder", "comentar", "回复", "回覆", "评论",
        "評論",
    ])

    static func texts(_ phrases: [String]) -> [RiskText] {
        phrases.map(RiskText.init)
    }
}
