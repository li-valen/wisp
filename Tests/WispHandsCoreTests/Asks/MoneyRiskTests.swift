import XCTest
@testable import WispHandsCore

/// Buttons that spend money without a word like "buy", each beside one that looks like it and costs nothing.
final class MoneyRiskTests: XCTestCase {
    private func assert(
        _ risk: Risk?, _ names: [String], dialog: String = "", kind: ElementKind? = .button, in app: FrontApp? = nil, line: UInt = #line
    ) {
        for name in names { XCTAssertEqual(AskKit.click(name, dialog, kind: kind, in: app), risk, name, line: line) }
    }

    // MARK: - Prices

    func testAButtonThatIsOnlyAPrice() {
        assert(.pay, [
            "$4.99", "US$ 4.99", "4,99 €", "€9.99/month", "$9.99 / mo", "USD 4.99", "4.99 USD", "£3.49", "1.299,00 €", "1 299,00 €", "9,99 € pro Monat", "$20/month",
            "₹499.00", "4,99 € par mois",
        ])
        assert(nil, ["4.99", "v4.99", "4.99 GB", "50%", "$", "€", "20:30", "2.50", "$0.00", "0,00 €", "Free", "$450K", "$1.2M"])
    }

    /// In a list, a table, a map or a shop window a price is only something to look at.
    func testAPriceElsewhereIsNoOffer() {
        for kind in [ElementKind.cell, .row, .link, .tab, .checkbox, .radio, nil] { assert(nil, ["$4.99", "4,99 €"], kind: kind) }
        assert(nil, ["$120", "€85"])
        assert(.pay, ["$5", "¥600"], in: AskKit.app("App Store", "com.apple.AppStore"))
    }

    func testAWordWithAPriceBehindIt() {
        let names = [
            "Rent for $3.99", "Rent HD $3.99", "Get – $0.99", "Unlock for $2.99", "Install for $2.99", "Transfer $50", "Send $20", "Tip $5", "Bid $40.00",
            "Join for $5/month", "Confirm $49.00", "Renew for $12.99", "Pledge €10", "Upgrade for $4.99/month", "Get Premium for $9.99",
        ]
        assert(.pay, names)
        assert(nil, [
            "Get $20 off", "Get $5 credit", "Save $5", "Continue shopping", "Add to cart $24.99", "Checkout $45.20", "Start for $0", "From $25", "Rent", "Get", "Get started",
            "Install", "Transfer", "Join", "View 3 offers from $12", "Up to $500", "Under $25", "Filter: $10 to $50",
        ])
        assert(nil, ["Get Shorty (DVD) $9.99", "Join the Dots: a puzzle book £4.99"])
        assert(nil, ["Join for $5/month", "Get Premium for $9.99", "Rent $1,200"], kind: .link)
    }

    /// The buttons that say most plainly what they cost must not be the ones that nobody is asked about.
    func testAPriceChangesNothingAboutWhatANameCosts() {
        let names = [
            "Place bid", "Place your bid", "Submit bid", "Confirm bid", "Increase bid", "Bid now", "Start free trial", "Start your 7-day free trial", "Start 30-day trial", "Begin trial", "Upgrade",
            "Upgrade now", "Upgrade to Pro", "Upgrade to Max", "Upgrade to Team", "Upgrade to Business", "Upgrade plan", "Upgrade account", "Upgrade your subscription", "Buy now", "Pay", "Subscribe",
        ]
        for name in names {
            for price in ["", " $45", " - $45.00", " – Only $19.99", ": US $45.00", " for $1", ", then $9.99/month", " then $20/mo", " at 9,99 €", " (€9.99 per month)", " · $5"] {
                assert(name == "Subscribe" && price.isEmpty ? nil : .pay, [name + price])
            }
        }
        assert(.pay, ["Start free trial – $9.99/mo after", "Place bid of $45", "Place $45 bid"])
    }

    func testMoreVerbsWithAPriceBehindThem() {
        assert(.pay, [
            "Order $49.00", "Order · $49.00", "Book for $129.99", "Book now - $129.99", "Deposit $500", "Top up $10", "Continue - $49.00", "Continue ($49.00)", "Withdraw $500", "Reload $25",
            "Sign up for $5/month", "Get Max $100/month", "Get Team $25/month", "Book it for $80",
        ])
        assert(nil, [
            "Order by price $10", "Order history", "Book a table", "Book details $20", "Booking $20", "Continue shopping", "Continue", "Top 10 under $50", "Top rated $49.99", "Deposit slip $20", "Sign in for $5 off",
            "Get Business cards $19.99", "Order total: $49.00", "Team dinner $45.00", "Maximum bid $45", "Current bid: $45.00", "Highest bid $45", "Your bid $45", "View trial, then $9.99/month",
        ])
        assert(nil, ["Order $49.00", "Book for $129.99", "Deposit $500", "Continue - $49.00", "Start free trial, then $9.99/month"], kind: .link)
    }

    // MARK: - Trials, upgrades and bids

    func testStartingATrial() {
        assert(.pay, [
            "Start free trial", "Start your 7-day free trial", "Start Trial", "Begin free trial", "Activate trial", "Start my free trial", "Probeabo starten",
            "Kostenlose Testphase starten", "Commencer l’essai gratuit", "Démarrer l’essai", "Iniciar prueba gratuita", "Comenzar prueba gratis", "开始免费试用", "開始試用",
            "Inizia la prova gratuita", "無料トライアルを開始",
        ])
        assert(nil, [
            "Get started", "Trial settings", "Trials", "View trial", "Trial ends in 3 days", "Start", "Cancel trial", "End trial", "Start date of the trial", "How to start a trial",
            "Starten", "Commencer", "Iniciar", "开始",
        ])
        assert(nil, ["Start free trial"], kind: .link)
    }

    func testUpgrading() {
        assert(.pay, [
            "Upgrade", "Upgrade Now", "Upgrade to Pro", "Upgrade to Premium", "Upgrade plan", "Upgrade my plan", "Upgrade your subscription", "Upgrade to a paid plan",
            "Upgrade to ChatGPT Plus", "Upgrade to Notion Business", "Upgrade to Acme Pro for $20/month",
            "Jetzt upgraden", "Passer à Premium", "升级会员",
        ])
        assert(nil, [
            "Upgrade notes", "Upgrade available", "Upgrade guide", "Upgrade later", "Upgrade to macOS 27", "Upgrade to version 5", "Upgrade complete", "Upgrade all packages",
            "Upgrade your account security", "Upgrade to our new pro editor", "Upgrade to Xcode 27", "Upgrades", "Upgrading…", "Passer", "立即升级",
        ])
        for kind in [ElementKind.link, .tab, .row, .cell] { assert(nil, ["Upgrade"], kind: kind) }
        for app in [AskKit.app("System Settings", AskKit.settings), AskKit.app("Notes", "com.apple.Notes"), AskKit.app("Photos", "com.apple.Photos")] {
            assert(nil, ["Upgrade", "Upgrade Now"], in: app)
        }
        assert(.pay, ["Upgrade"], in: AskKit.app("Safari", "com.apple.Safari", window: "Notion"))
    }

    func testBidding() {
        assert(.pay, ["Place bid", "Place your bid", "Bid now", "Confirm bid", "Submit bid", "Bid", "Increase bid", "Gebot abgeben", "Jetzt bieten", "Enchérir", "Pujar ahora", "出价"])
        assert(nil, ["Bids", "Bid history", "View bids", "My bids", "Retract bid", "Highest bid", "Forbid", "Bidding ends soon"])
    }

    // MARK: - A dialog that says what it costs

    private let goingOn = ["Continue", "OK", "Confirm", "Agree & Continue", "Accept and continue", "Yes, continue", "I agree", "Weiter", "Continuer", "Sí", "继续"]

    func testGoingOnWhereItSaysThatMoneyIsTaken() {
        for dialog in [
            "You will be charged $49.", "Pro plan. You'll be charged $49.00 today.", "Your card will be charged 9,99 €.", "$12.00/month, billed monthly.", "Total due today: $120",
            "After your free trial you pay $9.99 per month.", "Ihre Karte wird mit 9,99 € belastet.", "Votre carte sera débitée de 9,99 €.", "Se te cobrará 9,99 €.", "将从您的账户扣款 ¥68。",
        ] {
            assert(.pay, goingOn, dialog: dialog)
            assert(nil, ["Cancel", "Not now", "Learn more", "Back", "Close", "Abbrechen", "Annuler", "取消"], dialog: dialog)
        }
    }

    func testGoingOnWhereNothingIsTaken() {
        for dialog in [
            "", "You will not be charged.", "You won’t be charged $49 until you confirm.", "You were charged $49 on May 3.", "You have already been charged $49.",
            "Your payment of $49 was received.", "The battery is charged to 80%.", "There is no extra charge: $0.", "Your plan costs $49.", "We use cookies to remember your choices.",
            "Cancel your plan? Your free trial would go on for $9.99 per month.",
        ] {
            assert(nil, goingOn, dialog: dialog)
        }
        let terms = "These are the terms. " + String(repeating: "They go on and on. ", count: 60) + "For late books you will be charged $5."
        assert(nil, goingOn, dialog: terms)
    }

    /// Asking for the text of a dialog takes calls to the app, so only names that need it do that.
    func testOnlyNamesThatGoOnReadTheDialog() {
        func reads(_ name: String) -> Bool { RiskJudge.needs(.click(AskKit.target), in: ActionContext(kind: .button, name: name)).dialog }
        for name in goingOn { XCTAssertTrue(reads(name), name) }
        for name in ["Next", "Save", "Search", "$4.99", "Upgrade", "Sign", "Open", "Continue shopping"] { XCTAssertFalse(reads(name), name) }
    }

    // MARK: - Letters that only look like others

    func testLettersOfOtherAlphabetsAreReadAsTheyLook() {
        assert(.send, ["Ѕеnd", "Sеnd mеssаgе"])
        assert(.pay, ["Рау now", "Вuу nоw", "𝗕𝘂𝘆 𝗻𝗼𝘄", "𝐏𝐚𝐲"])
        assert(.delete, ["Dеlеtе fоrеvеr"])
        assert(.send, ["Отправить"])
        assert(.pay, ["Купить"])
        assert(nil, ["Отмена", "Далее", "Ακύρωση", "Сору", "Меню", "Рост", "Search"])
    }
}
