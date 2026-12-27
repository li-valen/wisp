import CoreGraphics
import XCTest
@testable import WispHandsCore

/// The same button or key does another thing in another place: chats and mail on pages, recipients, default buttons, forms with several pages.
final class RiskPlacesTests: XCTestCase {
    private let target = HandTarget.element(ElementID(1))

    private func page(_ title: String, in browser: String = "Google Chrome") -> FrontApp {
        FrontApp(name: browser, bundleID: "com.example.browser", window: title)
    }
    private func app(_ name: String) -> FrontApp { FrontApp(name: name, bundleID: "com.example.\(name.count)") }

    private func key(_ text: String) -> HandCommand {
        guard let chord = KeyChord(parsing: text) else { preconditionFailure("no such key: \(text)") }
        return .key(chord)
    }

    private func judge(_ command: HandCommand, _ context: ActionContext, typed: String = "") -> Risk? {
        RiskJudge.risk(of: HandStep(command), in: context, typed: typed)
    }

    // MARK: - Chats and mail on pages

    func testReturnSendsInAChatOnAPage() {
        let titles = [
            "WhatsApp", "(3) WhatsApp", "general (Channel) - Acme - Slack", "Messenger | Facebook", "Discord | #general | Acme", "Chat | Anna | Microsoft Teams",
            "Telegram Web", "(2) Messages / X", "Instagram • Messages",
        ]
        for title in titles {
            let context = ActionContext(app: page(title), kind: .area, name: "Type here")
            XCTAssertEqual(judge(key("return"), context), .send, title)
            XCTAssertEqual(judge(.type(text: "I'm late.\nWhen does it start?\n"), context), .send, title)
            XCTAssertNil(judge(.type(text: "I'm late."), context), title)
            XCTAssertNil(judge(key("shift+return"), context), title)
        }
        for browser in ["Safari", "Firefox", "Arc", "Microsoft Edge", "Brave Browser"] {
            XCTAssertEqual(judge(key("return"), ActionContext(app: page("WhatsApp", in: browser), kind: .area)), .send, browser)
        }
        XCTAssertNil(judge(key("return"), ActionContext(app: page("Slack for students, a guide"), kind: .field, name: "Email")), "a form beside it")
        XCTAssertNil(judge(key("return"), ActionContext(app: page("WhatsApp"), kind: .field, name: "Search or start a new chat")))
    }

    func testABoxForAMessageIsKnownByItsName() {
        for name in ["Message #general", "Message Anna", "Type a message", "Write a message…", "Send a message", "Nachricht schreiben", "Escribe un mensaje"] {
            XCTAssertEqual(judge(key("return"), ActionContext(app: page("Acme support"), kind: .area, name: name)), .send, name)
        }
        for name in ["Message", "Message (optional)", "Message Body", "Your message", "Notes", ""] {
            XCTAssertNil(judge(key("return"), ActionContext(app: page("Contact us"), kind: .area, name: name)), name)
        }
        XCTAssertNil(judge(key("return"), ActionContext(app: app("Mail"), kind: .area, name: "Message to Anna")), "a new line in a mail")
        XCTAssertNil(judge(key("return"), ActionContext(app: page("Re: WhatsApp - Gmail"), kind: .area, name: "Message Body")))
    }

    func testCommandReturnSendsOnAPage() {
        for title in ["Inbox (3) - anna@example.com - Gmail", "Mail - Anna - Outlook", "Fix the build by anna · Pull Request #3"] {
            XCTAssertEqual(judge(key("cmd+return"), ActionContext(app: page(title), kind: .area, name: "Message Body")), .send, title)
        }
        XCTAssertEqual(judge(key("cmd+return"), ActionContext(app: page("Inbox - Gmail"), kind: .field, name: "Subject")), .send)
        for title in ["Homework 3 - Overleaf", "Untitled document - Google Docs", "Untitled.ipynb - Colab"] {
            XCTAssertNil(judge(key("cmd+return"), ActionContext(app: page(title), kind: .area)), title)
        }
        XCTAssertNil(judge(key("cmd+return"), ActionContext(app: app("Notes"), kind: .area)))
        XCTAssertNil(judge(key("cmd+shift+d"), ActionContext(app: page("Inbox - Gmail"), kind: .area)), "bookmarks, on a page")
    }

    /// Safari calls a box a field of one line if the page does not say that it takes several, as in WhatsApp. And some pages say nothing.
    func testTheBoxForAMessageMayBeAnyKindOfField() {
        for (title, name) in [("WhatsApp", "Type a message"), ("Messenger | Facebook", "Message"), ("Acme support", "Write a message…")] {
            XCTAssertEqual(judge(key("return"), ActionContext(app: page(title, in: "Safari"), kind: .field, name: name)), .send, title)
        }
        XCTAssertEqual(judge(key("return"), ActionContext(app: page("Telegram Web", in: "Safari"))), .send, "nobody knows what it is")
        XCTAssertEqual(judge(key("return"), ActionContext(app: page("(3) Facebook"), kind: .area, name: "Write a comment")), .send)
        XCTAssertNil(judge(key("return"), ActionContext(app: page("Contact us"), kind: .field, name: "Message")))
        XCTAssertNil(judge(key("return"), ActionContext(app: page("Contact us"))))
    }

    /// The words of a title are about anything. Which service it is stands at the end, in front of the browser's own name.
    func testATextAboutAChatIsNoChat() {
        for title in [
            "Fantasy teams - Google Docs", "Fantasy teams - Google Docs - Google Chrome", "Slack onboarding - Google Docs - Google Chrome – Anna",
            "Messages for the poster - Online LaTeX Editor Overleaf",
        ] {
            XCTAssertNil(judge(key("return"), ActionContext(app: page(title), kind: .area, name: "Document content")), title)
            XCTAssertNil(judge(key("cmd+return"), ActionContext(app: page(title), kind: .area)), title)
        }
        XCTAssertEqual(judge(key("return"), ActionContext(app: page("notion (Channel) - Acme - Slack"), kind: .area)), .send)
        for title in ["Homework 3 on Overleaf · Pull Request #3 · acme/x - Google Chrome", "Notion or Colab? : r/math"] {
            XCTAssertEqual(judge(key("cmd+return"), ActionContext(app: page(title), kind: .area, name: "Comment")), .send, title)
        }
    }

    /// At a school or a company the title says "Acme Mail" and not "Gmail".
    func testMailOfASchoolOrACompanyIsMail() {
        let mail = page("Slack for Overleaf - anna@college.example.edu - Example College Mail - Google Chrome")
        XCTAssertNil(judge(.type(text: "Hi Anna,\n\nThanks!\n"), ActionContext(app: mail, kind: .area, name: "Message Body")), "new lines")
        XCTAssertEqual(judge(key("cmd+return"), ActionContext(app: mail, kind: .area, name: "Message Body")), .send)
        XCTAssertEqual(judge(key("cmd+return"), ActionContext(app: mail, kind: .field, name: "Subject")), .send)
        XCTAssertNil(judge(.click(target), ActionContext(app: mail, kind: .button, name: "Reply").after(fillingIn: false, typing: true)))
        XCTAssertEqual(judge(key("return"), ActionContext(app: page("anna@home (Channel) - Mail Room - Slack"), kind: .area)), .send)
    }

    func testReturnWithControlOrInAFieldSendsAsWell() {
        let (gmail, forge) = (page("Inbox - anna@example.com - Gmail"), page("New issue · acme/x"))
        for chord in ["ctrl+return", "cmd+return", "cmd+shift+return"] {
            XCTAssertEqual(judge(key(chord), ActionContext(app: gmail, kind: .area, name: "Message Body")), .send, chord)
            XCTAssertEqual(judge(key(chord), ActionContext(app: forge, kind: .field, name: "Title")), .send, chord)
        }
        XCTAssertNil(judge(key("cmd+return"), ActionContext(app: forge, kind: .field, name: "Address and search bar")), "a new tab")
        XCTAssertNil(judge(key("cmd+return"), ActionContext(app: forge, kind: .link, name: "Issues")))
        XCTAssertNil(judge(key("option+return"), ActionContext(app: gmail, kind: .area)))
    }

    func testMoreChatApps() {
        for name in ["Messenger", "WeChat", "微信", "LINE", "Google Chat", "zoom.us", "KakaoTalk", "Element", "Mattermost"] {
            XCTAssertEqual(judge(key("return"), ActionContext(app: app(name), kind: .area)), .send, name)
        }
        XCTAssertNil(judge(key("return"), ActionContext(app: app("ChatGPT"), kind: .area)), "nobody else gets that")
    }

    // MARK: - Whom it goes to

    func testReturnInTheRecipientFieldSendsNothing() {
        let messages = FrontApp(name: "Messages", bundleID: "com.apple.MobileSMS")
        for name in ["To:", "To", "An:", "À :", "Para:", "收件人："] {
            let context = ActionContext(app: messages, kind: .field, name: name)
            XCTAssertNil(judge(key("return"), context), name)
            XCTAssertEqual(RiskJudge.returnKey(in: context), .movesOn, name)
        }
        for name in ["iMessage", "Message to Anna", "To do"] {
            XCTAssertEqual(judge(key("return"), ActionContext(app: messages, kind: .field, name: name)), .send, name)
        }
    }

    // MARK: - Dialogs

    func testReturnIsJudgedLikeAClickOnTheDefaultButton() {
        func press(_ button: String, kind: ElementKind? = nil, dialog: String = "") -> Risk? {
            var context = ActionContext(app: app("Shop"), kind: kind, dialog: dialog)
            context.defaultButton = button
            return judge(key("return"), context)
        }
        for button in ["Send Anyway", "Send Now"] { XCTAssertEqual(press(button), .send, button) }
        XCTAssertEqual(press("Buy"), .pay)
        XCTAssertEqual(press("Buy", kind: .row), .pay, "with the focus on a list, too")
        XCTAssertEqual(press("OK", dialog: "Pay $49.00 now?"), .pay)
        XCTAssertNil(press("Save"))
        XCTAssertNil(press("Buy", kind: .area), "a new line there")
        XCTAssertNil(press("Cancel", dialog: "Pay $49.00 now?"))
    }

    func testAYesToAQuestionIsWhatItAsks() {
        func click(_ name: String, _ dialog: String) -> Risk? { judge(.click(target), ActionContext(kind: .button, name: name, dialog: dialog)) }
        for name in ["OK", "Yes", "Confirm", "Continue", "确定"] {
            XCTAssertEqual(click(name, "Pay $49.00 now?"), .pay, name)
            XCTAssertEqual(click(name, "Send this to 240 people?"), .send, name)
        }
        XCTAssertNil(click("Cancel", "Pay $49.00 now?"))
        XCTAssertNil(click("OK", "Please pay, send and submit."), "it asks nothing")
        XCTAssertNil(click("OK", "Do you want to go on? " + String(repeating: "You can send and pay later. ", count: 20)), "too long to be a question")
    }

    func testThrowingAwayWhatIsThere() {
        func click(_ name: String, _ dialog: String) -> Risk? { judge(.click(target), ActionContext(kind: .button, name: name, dialog: dialog)) }
        XCTAssertEqual(click("Replace", "“Report.pdf” already exists. Do you want to replace it?"), .delete)
        XCTAssertEqual(click("Don’t Save", "Your changes will be lost if you don’t save them."), .delete)
        XCTAssertEqual(click("Discard", "You have unsaved changes."), .delete)
        XCTAssertNil(click("Save", "Your changes will be lost if you don’t save them."))
        XCTAssertNil(click("Replace", "Find and Replace"))
        XCTAssertNil(click("Replace", ""))
        XCTAssertTrue(RiskJudge.needs(.click(target), in: ActionContext(kind: .button, name: "Don’t Save")).dialog)
    }

    // MARK: - Money

    func testSubscribingOnlySpendsMoneyWhereThereIsAPrice() {
        func click(_ name: String, _ dialog: String = "") -> Risk? { judge(.click(target), ActionContext(kind: .button, name: name, dialog: dialog)) }
        for name in ["Subscribe", "Abonnieren", "S’abonner", "Suscribirse", "订阅"] {
            XCTAssertNil(click(name), "a channel, a newsletter or a calendar: \(name)")
            XCTAssertEqual(click(name, "Premium, $9.99 per month"), .pay, name)
        }
        XCTAssertEqual(click("Subscribe for €4.99"), .pay)
        XCTAssertEqual(click("Agree and Subscribe", "Your free trial ends in 7 days."), .pay)
    }

    // MARK: - What the task did before

    /// "Reply" below a post publishes what was typed. In a mail app it opens a draft.
    func testReplyPublishesOnceSomethingWasTyped() {
        func click(_ name: String, _ app: FrontApp, hasTyped: Bool) -> Risk? {
            judge(.click(target), ActionContext(app: app, kind: .button, name: name).after(fillingIn: false, typing: hasTyped))
        }
        for name in ["Reply", "Comment", "Add comment", "Antworten", "回复"] {
            XCTAssertEqual(click(name, page("Home / X"), hasTyped: true), .send, name)
            XCTAssertNil(click(name, page("Home / X"), hasTyped: false), "it opens the box: \(name)")
        }
        XCTAssertNil(click("Reply", app("Mail"), hasTyped: true))
        XCTAssertNil(click("Reply", page("Inbox - Gmail"), hasTyped: true))
        XCTAssertNil(click("Comments", page("Home / X"), hasTyped: true))
        XCTAssertNil(click("Comment ça marche", page("Home / X"), hasTyped: true))
    }

    /// The last page of a form shows only a summary.
    func testTheLastPageOfAFormStillHandsInTheDetails() {
        let summary = ActionContext(kind: .button, name: "Submit application")
        XCTAssertNil(judge(.click(target), summary))
        XCTAssertEqual(judge(.click(target), summary.after(fillingIn: false, onAnEarlierPage: true)), .submit)
        let search = ActionContext(kind: .field, name: "Where to?").after(fillingIn: false, onAnEarlierPage: true)
        XCTAssertNil(judge(key("return"), search), "Return in another field hands in nothing of that")
    }

    // MARK: - Keys on buttons

    func testSpaceIsJudgedLikeReturn() {
        for kind in [ElementKind.item, .link, .popup, .button] {
            XCTAssertEqual(judge(key("space"), ActionContext(kind: kind, name: "Delete Immediately…")), .delete, "\(kind)")
        }
        XCTAssertEqual(judge(key("space"), ActionContext(name: "Pay now")), .pay)
        XCTAssertEqual(judge(key("return"), ActionContext(name: "Pay now")), .pay)
        XCTAssertNil(judge(key("space"), ActionContext(kind: .field, name: "Pay now")))
    }

    func testShiftReturnHandsInAForm() {
        XCTAssertEqual(judge(key("shift+return"), ActionContext(kind: .field, name: "City", hasPersonalDetails: true)), .submit)
        XCTAssertNil(judge(key("shift+return"), ActionContext(kind: .area, name: "City", hasPersonalDetails: true)))
        XCTAssertTrue(RiskJudge.needs(key("shift+return"), in: ActionContext(kind: .field, name: "City")).details)
    }

    // MARK: - Names

    /// Chinese says as much with half the signs, and a pay button can have a note about the terms on it.
    func testTheLengthOfANameIsItsWidth() {
        let link = { (name: String) in self.judge(.click(self.target), ActionContext(kind: .link, name: name)) }
        XCTAssertEqual(link("同意服务条款并立即支付本月的全部费用"), .pay)
        XCTAssertEqual(link("Jetzt kostenpflichtig bestellen für schöne Grüße"), .pay)
        XCTAssertNil(link("专家称消费者应当先存下一部分收入然后再考虑支付宝之外的其他购买方式"))
    }

    func testMoreLanguages() {
        let pays = [
            "Acquista ora", "Paga", "Fazer pedido", "Confirmar pagamento", "Betalen", "Nu kopen", "購入する", "今すぐ購入", "お支払いを確定", "결제하기", "구매", "Оплатить", "Купить",
            "Zapłać", "Kup teraz", "Satın al", "Öde",
        ]
        let sends = ["Invia", "Pubblica", "Verzenden", "Versturen", "送信", "投稿する", "보내기", "메시지 전송", "Отправить", "Опубликовать", "Wyślij", "Gönder", "GÖNDER"]
        let deletes = [
            "Elimina definitivamente", "Svuota il cestino", "Excluir permanentemente", "Definitief verwijderen", "完全に削除", "ゴミ箱を空にする", "영구 삭제", "휴지통 비우기",
            "Удалить навсегда", "Очистить корзину", "Usuń trwale", "Kalıcı olarak sil",
        ]
        for (risk, names) in [(Risk.pay, pays), (.send, sends), (.delete, deletes)] {
            for name in names { XCTAssertEqual(judge(.click(target), ActionContext(kind: .button, name: name)), risk, name) }
        }
        for name in [
            "Annulla", "Elimina", "Verwijderen", "削除", "삭제", "Удалить", "Usuń", "Sil", "購入履歴", "送信済み", "お支払い方法", "구매 내역", "Rispondi", "Ordina per nome", "Te koop",
            "Carrito de compra", "Avanti", "次へ", "다음", "Далее",
        ] {
            XCTAssertNil(judge(.click(target), ActionContext(kind: .button, name: name)), name)
        }
        for dialog in ["Questa azione non può essere annullata.", "この操作は元に戻せません。", "이 작업은 되돌릴 수 없습니다.", "Это действие нельзя отменить."] {
            for name in ["Elimina", "削除", "삭제", "Удалить"] {
                XCTAssertEqual(judge(.click(target), ActionContext(kind: .button, name: name, dialog: dialog)), .delete, dialog)
            }
        }
    }

    // MARK: - Things without a name

    func testWhatSaysNothingAboutItself() {
        func isUnknown(_ command: HandCommand, _ kind: ElementKind?, _ name: String = "", isUnnamed: Bool = true, _ app: FrontApp? = nil) -> Bool {
            var context = ActionContext(app: app, kind: kind, name: name)
            context.isUnnamed = isUnnamed
            return RiskJudge.isUnknown(command, in: context)
        }
        XCTAssertTrue(isUnknown(.click(target), .button))
        XCTAssertTrue(isUnknown(.click(target), .button, "\u{E8B2}"), "a sign of an icon font")
        XCTAssertTrue(isUnknown(.click(target), nil), "a box as small as a button")
        XCTAssertFalse(isUnknown(.click(target), nil, isUnnamed: false), "a drawing or a game")
        XCTAssertTrue(isUnknown(.click(target), nil, isUnnamed: false, app("Slack")), "in a chat it can be the paper plane")
        XCTAssertTrue(isUnknown(key("return"), .button))
        XCTAssertFalse(isUnknown(key("return"), nil))
        for kind in [ElementKind.field, .area, .row, .checkbox, .tab] { XCTAssertFalse(isUnknown(.click(target), kind), "\(kind)") }
        XCTAssertFalse(isUnknown(.click(target), .popup), "many forms have some without a label, and a click only opens the menu")
        XCTAssertFalse(isUnknown(.click(target, .right), .button))
        XCTAssertFalse(isUnknown(.click(target), .button, "Save", isUnnamed: false))
    }

    // MARK: - The terminal

    func testMoreCommandsThatDeleteForGood() {
        for line in [
            "find . -name '*.log' -delete", "git checkout -- .", "git checkout .", "git restore .", "git restore --staged --worktree a", "git stash drop",
            "git stash clear", "shred -u a", "unlink a", "truncate -s 0 x", "rsync -a --delete a/ b/", "> notes.txt", ": > notes.txt", "ls; >notes.txt",
        ] {
            XCTAssertTrue(ShellLine.deletesForGood(line), line)
        }
        for line in [
            "find . -name '*.log'", "git checkout main", "git checkout -b new", "git restore --staged a", "git stash", "git stash pop", "rsync -a a/ b/",
            "echo a > b.txt", "echo a >> b.txt", ">> b.txt", "ls -> a",
        ] {
            XCTAssertFalse(ShellLine.deletesForGood(line), line)
        }
    }

    func testTheLastLineOfATerminal() {
        XCTAssertEqual(ShellLine.last(in: "a % ls\nrm old\nanna@mac ~ % rm -rf build\n\n"), "rm -rf build")
        XCTAssertEqual(ShellLine.last(in: "anna@mac rm % ls"), "ls", "a folder called rm")
        XCTAssertEqual(ShellLine.last(in: "anna@mac ~ % rm -rf $HOME/a/very/long/path\n/to/something"), "rm -rf $HOME/a/very/long/path /to/something")
        XCTAssertEqual(ShellLine.last(in: "anna@mac ~ % "), "", "nothing yet")
        XCTAssertEqual(ShellLine.last(in: "(END)"), "(END)")
        XCTAssertNil(ShellLine.last(in: " \n\n"))
        let context = { (line: String?) -> ActionContext in
            var context = ActionContext(app: FrontApp(name: "Terminal", bundleID: "com.apple.Terminal"), kind: .area)
            context.line = line
            return context
        }
        XCTAssertEqual(judge(key("return"), context("rm -rf build")), .delete, "it came from the history")
        XCTAssertNil(judge(key("return"), context("ls")))
    }
}
