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
        assert(nil, ["Get Shorty (DVD) $9.99", "Join the Dots: a puzzle book £4.99"], kind: .link)
    }

    // MARK: - A dialog that says what it costs
}
