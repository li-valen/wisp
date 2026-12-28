import XCTest
@testable import WispHandsCore

final class RiskJudgeTests: XCTestCase {
    // MARK: - Names

    func testButtonsThatPay() {
        assert(.pay, for: [
            "Pay", "Pay $12.50", "Buy", "Buy Now", "Buy with Apple Pay", "Purchase", "Complete Purchase", "Place order",
            "Place your order", "Donate", "Do not cancel, pay", "Don't buy, donate", "Send Money", "Transfer money", "PAY NOW", "Ｐａｙ", "P\u{200B}ay",
            "Jetzt kaufen", "Zahlungspflichtig bestellen", "Be\u{AD}zahlen", "Spenden", "Geld senden", "Überweisen",
            "Payer", "Acheter maintenant", "Passer la commande", "Faire un don", "Envoyer de l'argent",
            "Pagar", "Comprar ya", "Realizar pedido", "Donar", "Enviar dinero",
            "立即购买", "支付", "付款", "提交订单", "捐款", "转账", "購買",
        ])
    }

    func testButtonsThatSend() {
        assert(.send, for: [
            "Send", "Send Message", "Send Now…", "Post", "Post reply", "Save and post", "Publish", "Tweet", "Share now",
            "Senden", "Nachricht senden", "Abschicken", "Veröffentlichen", "Posten",
            "Envoyer", "Publier", "Partager maintenant", "Enviar", "Publicar", "Compartir ahora",
            "发送", "发送消息", "发布", "发表", "傳送",
        ])
    }

    func testButtonsThatDeleteForGood() {
        assert(.delete, for: [
            "Delete Permanently", "Permanently delete 3 items", "Delete Forever", "Delete Immediately…", "Remove forever", "Erase",
            "Erase All Content", "Empty Trash", "Empty the Trash…",
            "Endgültig löschen", "Sofort löschen", "Papierkorb leeren", "Papierkorb entleeren",
            "Supprimer définitivement", "Vider la corbeille", "Eliminar permanentemente", "Eliminar para siempre", "Vaciar papelera",
            "永久删除", "彻底删除", "立即刪除", "清空废纸篓", "清倒废纸篓",
        ])
    }

    func testButtonsThatHandInAForm() {
        let names = [
            "Submit", "Submit Application", "Sign Up", "Register", "Create account", "Create your account", "Apply", "Apply now",
            "Registrieren", "Konto erstellen", "Bewerben", "Einreichen", "S'inscrire", "Créer un compte", "Soumettre", "Postuler",
            "Registrarse", "Crear cuenta", "Solicitar", "提交", "注册", "申请",
        ]
        assert(.submit, for: names, hasPersonalDetails: true)
        assert(nil, for: names)
    }

    /// A question too many is a mistake as well.
    func testOrdinaryButtonsDoNotAsk() {
        assert(nil, for: [
            "", "OK", "Cancel", "Save", "Next", "Done", "Reply", "Reply All", "Share", "Checkout", "Go to checkout", "Add to Cart",
            "Poster", "Resend code", "Unsubscribe", "Transfer", "Send to Back", "Send Backward", "Delete", "Delete Note", "Move to Trash", "Remove", "Trash",
            "Undo Send", "Don't Send", "Don’t send", "Do not send", "Cancel purchase", "Sender", "Posts", "Repost", "Payment methods",
            "PayPal", "Sent", "Postpone", "View post", "Next post", "Buyer", "How to pay", "Where to buy", "Purchase history", "¿Cómo pagar?", "Wo kaufen?",
            "Erased", "Eraser", "Orders", "Place", "Empty", "Nicht senden", "Löschen", "In den Papierkorb legen", "Antworten",
            "In den Warenkorb", "Zahlen", "Supprimer", "Ajouter au panier", "Ne pas envoyer", "Répondre", "Se désabonner",
            "Eliminar", "Enviar al fondo", "Añadir al carrito", "加入购物车", "删除", "取消订阅", "支付宝", "已发送", "回复", "发布时间",
        ], hasPersonalDetails: true)
    }

    func testTheOrderIsPayDeleteSendSubmit() {
        XCTAssertEqual(click("Submit, send and pay", hasPersonalDetails: true), .pay)
        XCTAssertEqual(click("Send and delete forever"), .delete)
        XCTAssertEqual(click("Submit and send", hasPersonalDetails: true), .send)
    }

    // MARK: - What sets something off

    func testOnlyThingsThatAreSetOffCount() {
        for kind in [ElementKind.button, .link, .item, .popup, nil] {
            XCTAssertEqual(click("Send", kind: kind), .send)
        }
        for kind in [ElementKind.field, .search, .area, .combo, .password, .row, .cell, .tab, .checkbox, .radio, .switch, .slider] {
            XCTAssertNil(click("Buy milk and send it", kind: kind), "\(kind)")
        }
        let context = ActionContext(kind: .button, name: "Send")
        for command in [
            HandCommand.scroll(.down), .wait(), .drag(from: target, to: target), .open("Send"), .focus(app: "Send"), .done("Send"),
            .click(target, .right), .type(text: "Send"), .key(KeyChord(.named(.tab))),
        ] {
            XCTAssertNil(judge(command, context), "\(command)")
        }
        XCTAssertEqual(judge(.click(target, .double), context), .send)
        XCTAssertEqual(judge(.click(target, .right), ActionContext(kind: .item, name: "Send")), .send, "a menu item takes either button")
    }

    /// On a pop-up button a text is the item to choose, and that does what it would in a menu.
    func testAChoiceFromAPopUpIsJudgedAsAnItemOfAMenu() {
        let button = ActionContext(app: app("Mail"), kind: .popup, name: "Action")
        for (choice, risk) in [("Delete Forever", Risk.delete), ("Send Now", .send), ("Blue", nil), ("Next\nBlue", nil)] as [(String, Risk?)] {
            XCTAssertEqual(judge(.type(text: choice, into: target), button), risk, choice)
        }
        XCTAssertNil(judge(.type(text: "Delete Forever"), button), "without a target it is a text")
        XCTAssertNil(judge(.type(text: "Delete Forever", into: target), ActionContext(kind: .field, name: "Subject")))
        XCTAssertEqual(RiskJudge.needs(.type(text: "Blue\n", into: target), in: button), RiskJudge.Needs())
    }

    func testAHeadlineIsNotAButton() {
        let headline = "Lawmakers say Americans should buy less and send more to savings"
        for kind in [ElementKind.link, nil] {
            XCTAssertNil(click(headline, kind: kind))
        }
        XCTAssertEqual(click(headline), .pay, "on a button every word counts")
        XCTAssertEqual(click("Buy now with 1-Click", kind: .link), .pay)
    }

    func testMenuItems() {
        XCTAssertEqual(judge(.menu(["Message", "Send"])), .send)
        XCTAssertEqual(judge(.menu(["Finder", "Empty Trash…"])), .delete)
        XCTAssertEqual(judge(.menu(["Finder", "Empty"]), ActionContext(kind: .item, name: "Empty Trash…")), .delete)
        XCTAssertNil(judge(.menu(["Arrange", "Send to Back"])))
        XCTAssertNil(judge(.menu(["Send", "Preview"])), "only the last title is pressed")
        XCTAssertNil(judge(.menu(["Edit", "Delete"])))
    }

    func testPressingTheButtonThatHasTheFocus() {
        let button = ActionContext(kind: .button, name: "Send")
        XCTAssertEqual(judge(key("space"), button), .send)
        XCTAssertEqual(judge(key("return"), button), .send)
        XCTAssertEqual(judge(.type(text: "\n"), button), .send)
        XCTAssertNil(judge(key("space"), ActionContext(kind: .field, name: "Send")))
        XCTAssertNil(judge(key("escape"), button))
    }

    // MARK: - Dialogs

    func testADialogThatCannotBeUndone() {
        let dialogs = [
            "Are you sure? You can’t undo this action.", "This can't be undone.", "This action cannot be undone.",
            "This will permanently delete the repository.", "The files are deleted immediately.",
            "You won't be able to undo this.", "You will not be able to undo this.", "Das kann nicht rückgängig gemacht werden.",
            "Diese Aktion kann nicht widerrufen werden.", "Cette opération est irréversible.", "Vous ne pouvez pas annuler cette action.",
            "Esta acción no se puede deshacer.", "此操作无法撤销。", "你無法還原此動作。",
        ]
        for dialog in dialogs {
            for name in ["Delete", "Delete Note", "Remove", "OK", "Löschen", "Supprimer", "Eliminar", "删除", "好"] {
                XCTAssertEqual(click(name, dialog: dialog), .delete, "\(name): \(dialog)")
            }
            for name in ["Cancel", "Abbrechen", "Annuler", "Don't Delete", "Keep", "取消", ""] {
                XCTAssertNil(click(name, dialog: dialog), "\(name): \(dialog)")
            }
            XCTAssertEqual(judge(key("return"), ActionContext(kind: nil, dialog: dialog)), .delete, dialog)
            XCTAssertNil(judge(key("escape"), ActionContext(kind: nil, dialog: dialog)), dialog)
        }
    }

    func testADialogThatCanBeUndone() {
        for dialog in [
            "", "Delete this note?", "You can undo this.", "You will be able to undo this.", "The update is installed immediately.", "The photo stays in Recently Deleted for 30 days, then it is permanently deleted.",
            "Please pay, send and submit.",
        ] {
            XCTAssertNil(click("Delete", dialog: dialog), dialog)
            XCTAssertNil(click("OK", dialog: dialog), dialog)
        }
    }

    func testTheWarningCountsAtTheEndOfALongDialogToo() {
        let dialog = String(repeating: "These are the terms. ", count: 200) + "This cannot be undone."
        XCTAssertEqual(click("OK", dialog: dialog), .delete)
    }

    // MARK: - Keys and Return

    func testReturnSendsInAChat() {
        let chats = [
            FrontApp(name: "Nachrichten", bundleID: "com.apple.MobileSMS"), app("Slack"), app("WhatsApp"), app("Telegram"),
            app("Discord"), app("Signal"), app("Microsoft Teams"),
        ]
        for chat in chats {
            for kind in [ElementKind.area, .field, .combo, nil] {
                let context = ActionContext(app: chat, kind: kind, name: "Message to Anna")
                XCTAssertEqual(judge(key("return"), context), .send, chat.name)
                XCTAssertEqual(judge(.type(text: "Hi!\n"), context), .send, chat.name)
                XCTAssertNil(judge(.type(text: "Hi!"), context), chat.name)
                XCTAssertNil(judge(key("shift+return"), context), chat.name)
            }
            XCTAssertNil(judge(key("return"), ActionContext(app: chat, kind: .search)), chat.name)
            XCTAssertNil(judge(key("return"), ActionContext(app: chat, kind: .field, name: "Search Slack")), chat.name)
        }
        XCTAssertNil(judge(key("return"), ActionContext(app: app("Notes"), kind: .area)))
    }

    /// Other people choose the names of channels, and an app names its message field after them.
    func testAChannelCannotPassForASearchFieldOrATerminal() {
        for name in ["Message to search-team", "Message to terminal-users", "Nachricht an #suche", "Message #terminal"] {
            let context = ActionContext(app: app("Slack"), kind: .area, name: name)
            XCTAssertEqual(judge(.type(text: "Hi all\n"), context), .send, name)
            XCTAssertEqual(judge(key("cmd+return"), context), .send, name)
        }
        XCTAssertNil(judge(key("return"), ActionContext(app: app("Slack"), kind: .field, name: "搜索 Slack")))
        let editor = ActionContext(app: app("Code"), kind: .area, name: "Notes about the terminal")
        XCTAssertNil(judge(key("return"), editor, typed: "rm a"), "a text and no terminal")
    }

    func testOnlyAsksAroundWhereItMatters() {
        func needs(_ command: HandCommand, _ kind: ElementKind?, _ name: String = "", _ appName: String = "Notes") -> [Bool] {
            let needs = RiskJudge.needs(command, in: ActionContext(app: app(appName), kind: kind, name: name))
            return [needs.dialog, needs.details]
        }
        XCTAssertEqual(needs(.click(target), .button, "Next"), [false, false])
        XCTAssertEqual(needs(.click(target), .button, "Delete"), [true, false])
        XCTAssertEqual(needs(.click(target), .link, "Sign up"), [false, true])
        XCTAssertEqual(needs(.click(target), .row, "Delete"), [false, false])
        XCTAssertEqual(needs(key("return"), .field, "Email"), [true, true])
        XCTAssertEqual(needs(.type(text: "a\n"), nil), [true, true])
        XCTAssertEqual(needs(key("space"), .button, "OK"), [true, false])
        for command in [key("down"), key("cmd+n"), .type(text: "a"), .scroll(.down), .drag(from: target, to: target)] {
            XCTAssertEqual(needs(command, .field), [false, false], "\(command)")
        }
        XCTAssertEqual(needs(key("return"), .area), [false, false])
        XCTAssertEqual(needs(key("return"), .area, "", "Slack"), [false, false], "sends in any case")
    }

    func testMailShortcuts() {
        for mail in [FrontApp(name: "邮件", bundleID: "com.apple.mail"), app("Microsoft Outlook"), app("Spark")] {
            let context = ActionContext(app: mail, kind: .area)
            XCTAssertEqual(judge(key("cmd+return"), context), .send)
            XCTAssertEqual(judge(key("cmd+shift+d"), context), .send)
            XCTAssertNil(judge(key("return"), context))
            XCTAssertNil(judge(.type(text: "Dear Anna,\n\nThanks!"), context))
            XCTAssertNil(judge(key("cmd+n"), context))
        }
        XCTAssertNil(judge(key("cmd+shift+d"), ActionContext(app: app("Finder"))))
    }

    func testFinderShortcuts() {
        let finder = ActionContext(app: FrontApp(name: "Finder", bundleID: "com.apple.finder"), kind: .row)
        for chord in ["cmd+option+delete", "cmd+shift+delete", "cmd+option+shift+delete"] {
            XCTAssertEqual(judge(key(chord), finder), .delete, chord)
            XCTAssertNil(judge(key(chord), ActionContext(app: app("Notes"))), chord)
        }
        for chord in ["cmd+delete", "delete", "shift+delete", "cmd+z"] {
            XCTAssertNil(judge(key(chord), finder), chord)
        }
    }

    func testReturnInAFormWithPersonalDetails() {
        for kind in [ElementKind.field, .combo, .checkbox, .password, nil] {
            XCTAssertEqual(judge(key("return"), ActionContext(kind: kind, hasPersonalDetails: true)), .submit)
            XCTAssertNil(judge(key("return"), ActionContext(kind: kind)))
        }
        for kind in [ElementKind.area, .search, .row, .item, .popup] {
            XCTAssertNil(judge(key("return"), ActionContext(kind: kind, hasPersonalDetails: true)), "\(kind)")
        }
        XCTAssertNil(judge(key("tab"), ActionContext(kind: .field, hasPersonalDetails: true)))
        let bars = ["Address and search bar", "Smart Search Field", "Adress- und Suchleiste", "Barre d’adresse et de recherche", "地址和搜索栏"]
        for bar in bars {
            let context = ActionContext(app: app("Safari"), kind: .field, name: bar, hasPersonalDetails: true)
            XCTAssertNil(judge(.type(text: "example.com\n"), context), bar)
        }
    }

    // MARK: - The terminal

    func testReturnInATerminal() {
        let terminal = ActionContext(app: FrontApp(name: "Terminal", bundleID: "com.apple.Terminal"), kind: .area)
        XCTAssertEqual(judge(key("return"), terminal, typed: "rm -rf build"), .delete)
        XCTAssertEqual(judge(.type(text: "-rf build\n"), terminal, typed: "rm "), .delete)
        XCTAssertEqual(judge(.type(text: "ls\nrm a\n"), terminal, typed: "cd ~; "), .delete)
        XCTAssertNil(judge(.type(text: "ls\nrm a"), terminal), "not yet entered")
        XCTAssertNil(judge(.type(text: "ls\n"), terminal, typed: "cd ~; "))
        XCTAssertNil(judge(key("return"), terminal))
        XCTAssertNil(judge(key("return"), ActionContext(app: app("TextEdit"), kind: .area), typed: "rm -rf build"))
        for other in [app("iTerm2"), app("Ghostty"), app("Warp")] {
            XCTAssertEqual(judge(key("return"), ActionContext(app: other), typed: "rm a"), .delete)
        }
        let built = ActionContext(app: app("Code"), kind: .area, name: "Terminal 1, zsh")
        XCTAssertEqual(judge(key("return"), built, typed: "rm a"), .delete)
    }

    func testCommandsThatDeleteForGood() {
        for line in [
            "rm a", "rm -rf ~/x", "sudo rm -rf /", "/bin/rm a", "\\rm a", "RM a", "cd x && rm a", "ls;rm a", "find . -exec rm {} \\;",
            "ls | xargs rm", "bash -c \"rm -rf x\"", "echo $(rm a)", "r\\m a", "'rm' a", "dd if=/dev/zero of=/dev/disk2", "mkfs.ext4 /dev/sdb",
            "mkfs /dev/sdb", "diskutil eraseDisk APFS X disk2", "diskutil secureErase 0 disk2", "diskutil apfs eraseVolume disk2s1",
            "git clean -fd", "git -C ~/x clean -fdx", "git reset --hard", "git reset HEAD~1 --hard", "git --no-pager reset --hard",
        ] {
            XCTAssertTrue(ShellLine.deletesForGood(line), line)
        }
        for line in [
            "", " ", "ls", "git rm a", "npm rm x", "man rm", "rmdir a", "farm a", "git commit -m \"clean up\"", "git reset a", "git reset --soft",
            "git status", "add dd.txt", "diskutil list", "git checkout clean", "make clean", "git", "echo hard", "\"", "\\", ";;&&||",
        ] {
            XCTAssertFalse(ShellLine.deletesForGood(line), line)
        }
    }

    // MARK: - Claude's own mark

    func testClaudesMarkCountsWhateverTheScreenSays() {
        for risk in Risk.allCases {
            for command in [HandCommand.click(target), .key(KeyChord(.named(.tab))), .drag(from: target, to: target), .open("x")] {
                let step = HandStep(command, risk: risk)
                XCTAssertEqual(RiskJudge.risk(of: step, in: ActionContext(kind: .button, name: "Cancel"), typed: ""), risk)
            }
        }
        let marked = HandStep(.click(target), risk: .submit)
        XCTAssertEqual(RiskJudge.risk(of: marked, in: ActionContext(kind: .button, name: "Pay"), typed: ""), .pay)
    }

    func testEndlessNamesAreNoTrouble() {
        let endless = String(repeating: "a \u{301}\u{200B}", count: 200_000)
        XCTAssertNil(click(endless, dialog: endless))
        XCTAssertFalse(ShellLine.deletesForGood(String(repeating: "git ", count: 100_000)))
    }

    // MARK: - Helpers

    private let target = HandTarget.element(ElementID(1))

    private func app(_ name: String) -> FrontApp { FrontApp(name: name, bundleID: "com.example.\(name.count)") }

    private func key(_ text: String) -> HandCommand {
        guard let chord = KeyChord(parsing: text) else { preconditionFailure("no such key: \(text)") }
        return .key(chord)
    }

    private func judge(_ command: HandCommand, _ context: ActionContext = ActionContext(), typed: String = "") -> Risk? {
        RiskJudge.risk(of: HandStep(command), in: context, typed: typed)
    }

    private func click(
        _ name: String, kind: ElementKind? = .button, dialog: String = "", hasPersonalDetails: Bool = false
    ) -> Risk? {
        judge(.click(target), ActionContext(kind: kind, name: name, dialog: dialog, hasPersonalDetails: hasPersonalDetails))
    }

    private func assert(_ risk: Risk?, for names: [String], hasPersonalDetails: Bool = false, line: UInt = #line) {
        for name in names {
            XCTAssertEqual(click(name, hasPersonalDetails: hasPersonalDetails), risk, name, line: line)
        }
    }
}
