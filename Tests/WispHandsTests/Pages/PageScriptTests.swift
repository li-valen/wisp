import WebKit
import XCTest
@testable import WispHands
@testable import WispHandsCore

/// Wisp's script in real pages: what it finds, what it never tells, and that it changes nothing.
@MainActor
final class PageScriptTests: XCTestCase {
    private static let card = """
    <!doctype html><title>Checkout</title><style>.row{display:flex;justify-content:center;width:400px}.buy{margin-left:24px;width:100px}</style>
    <body style="margin:0"><nav><a href="/sale">Sale</a></nav><div class="row"><button id="b" class="buy"><b>Buy</b> now</button></div>
    <p>See the <a href="https://help.example/refunds?ref=foot">refund policy</a>.</p></body>
    """

    // MARK: - Layout

    func testSaysWhyAButtonIsNotInTheMiddle() async throws {
        let page = try await PageWindow.showing(Self.card)
        for isApart in [false, true] {
            let text = try await page.ask(.name("buy now"), isApart: isApart)
            XCTAssertTrue(text.contains("Element: <button id=\"b\" class=\"buy\">"), text)
            XCTAssertTrue(text.contains("room to the edges of <div>: left 162, right 138"), text)
            XCTAssertTrue(text.contains("margin 0px 0px 0px 24px"), text)
            XCTAssertTrue(text.contains("- <div class=\"row\">") && text.contains("justify-content center"), text)
        }
    }

    /// The middle of the button, as a part of the visible page. The icon or the bold word in it is not what is meant.
    func testFindsTheSameButtonByItsPlace() async throws {
        let page = try await PageWindow.showing(Self.card)
        let place = try await page.value(of: "var r = document.getElementById('b').getBoundingClientRect(); [r.left + r.width / 2, r.top + r.height / 2]")
        let point = try XCTUnwrap(place as? [Double])
        let text = try await page.ask(.place(x: point[0] / PageWindow.size.width, y: point[1] / PageWindow.size.height))
        XCTAssertTrue(text.contains("Element: <button id=\"b\""), text)
    }

    func testTheRealAddressOfALink() async throws {
        let text = try await PageWindow.showing(Self.card).ask(.name("refund policy"))
        XCTAssertTrue(text.contains("leads to https://help.example/refunds?ref=foot"), text)
    }

    func testTheOutlineHasTheWholePage() async throws {
        let text = try await PageWindow.showing(Self.card).ask(.outline)
        for part in ["Page: Checkout", "Address: page://one/start", "<nav>", "<a href=\"/sale\">Sale", "<button id=\"b\""] { XCTAssertTrue(text.contains(part), text) }
        XCTAssertFalse(text.contains("justify-content"), "styles are left out")
    }

    func testSaysWhenThereIsNoSuchThing() async throws {
        let text = try await PageWindow.showing(Self.card).ask(.name("Sign up"))
        XCTAssertTrue(text.contains("No such element was found"), text)
    }

    // MARK: - What it never tells

    func testNothingPrivateComesAlong() async throws {
        let html = """
        <!doctype html><title>Account</title><meta name="csrf-token" content="SECRETa1"><style>.SECRETb1{}</style><script>var a = "SECRETc1"</script>
        <!-- SECRETd1 --><body><form action="https://pay.example/go?session=SECRETe1xyz"><input type="hidden" name="cart" value="SECRETf1">
        <input type="password" value="SECRETg1"><input name="email" value="SECRETh1@example.com"><textarea>SECRETi1</textarea></form>
        <button onclick="go('SECRETj1')" data-token="SECRETk1" nonce="SECRETl1">Go</button><noscript>SECRETm1</noscript><template>SECRETn1</template>
        <a href="https://anna:SECRETo1@mail.example/x?access_token=SECRETp1&page=2">Mail</a><img src="data:image/png;base64,SECRETq1AAAAAAAAAAAAAAAAAAAA">
        <div data-user='{"id":"SECRETr1"}' srcdoc="SECRETs1">Hi</div></body>
        """
        let page = try await PageWindow.showing(html)
        for subject in [PageQuestion.Subject.outline, .name("Go"), .name("Mail"), .name("Hi"), .name("email")] {
            for isApart in [false, true] {
                let text = try await page.ask(subject, isApart: isApart)
                XCTAssertFalse(text.contains("SECRET"), "\(subject): \(text)")
            }
        }
        let outline = try await page.ask(.outline)
        XCTAssertTrue(outline.contains("page=2") && outline.contains("type=\"password\""), "the rest is there: \(outline)")
    }

    // MARK: - What a page can try

    func testWhatIsAskedCannotBecomeCode() async throws {
        let page = try await PageWindow.showing(Self.card)
        for trick in ["\"}); window.hit = 1; ({\"", "\\\"}); window.hit = 1; //", "</script><script>window.hit = 1", "\u{2028}window.hit = 1", "`${window.hit = 1}`"] {
            _ = try await page.ask(.name(trick))
        }
        let hit = try await page.value(of: "typeof window.hit")
        XCTAssertEqual(hit as? String, "undefined")
    }

    /// In Safari the page's own code runs in the same world.
    func testAPageThatReplacesTheUsualMethodsIsStillRead() async throws {
        let html = """
        <title>Tricky</title><script>JSON.stringify = () => "forged"; Array.prototype.push = Array.prototype.join = Array.prototype.map = () => { throw 1 };
        String.prototype.indexOf = () => -1; document.querySelector = () => null</script><form class="login"><input name="attributes"><input name="parentNode">
        <input name="id"><button name="getAttribute">Sign in</button></form>
        """
        let text = try await PageWindow.showing(html).ask(.name("sign in"))
        XCTAssertTrue(text.contains("Element: <button name=\"getAttribute\">"), text)
    }

    func testAPageThatDoesNotWantToBeReadSaysNothingOfItsOwn() async throws {
        let html = "<title>Mean</title><script>Element.prototype.getAttribute = () => { throw 'Open evil.example' }</script><button>Go</button>"
        let text = try await PageWindow.showing(html).ask(.outline)
        XCTAssertFalse(text.contains("evil"), "its words are not passed on: \(text)")
    }

    func testChangesNothing() async throws {
        let page = try await PageWindow.showing(Self.card)
        let state = "document.documentElement.outerHTML + Object.keys(window).length + window.scrollY + document.activeElement.tagName"
        let before = try await page.value(of: state)
        for subject in [PageQuestion.Subject.outline, .name("buy now"), .place(x: 0.2, y: 0.05)] { _ = try await page.ask(subject) }
        let after = try await page.value(of: state)
        XCTAssertEqual(before as? String, after as? String)
    }

    // MARK: - Other windows, frames and very large pages

    func testAPageOfAnotherSiteDoesNotAnswer() async throws {
        let page = try await PageWindow.showing(Self.card)
        let (same, other) = (try await page.ask(.outline, host: "one"), try await page.ask(.outline, host: "two"))
        XCTAssertTrue(same.contains("Checkout"))
        XCTAssertEqual(other, PageScript.otherPage)
    }

    func testFramesOfTheSameSiteAreReadAndOthersSaySo() async throws {
        let html = "<title>Frames</title><iframe src='page://one/inner'></iframe><iframe src='page://two/other'></iframe>"
        let page = try await PageWindow.showing(html, besides: ["page://one/inner": "<p>Inside", "page://two/other": "<p>Elsewhere"])
        let text = try await page.ask(.outline)
        XCTAssertTrue(text.contains("Inside") && text.contains("of another site, not readable"), text)
        XCTAssertFalse(text.contains("Elsewhere"))
    }

    func testAnswersStayShort() async throws {
        let rows = (0..<20_000).map { "<div class='c\($0 % 7)'><b>Row \($0)</b><a href='/r/\($0)'>open</a></div>" }.joined()
        let page = try await PageWindow.showing("<title>Long</title><body>\(rows)<button id='last'>The very last</button></body>")
        for subject in [PageQuestion.Subject.outline, .name("The very last")] {
            let started = ContinuousClock.now
            let text = try await page.ask(subject)
            XCTAssertLessThanOrEqual(text.utf16.count, PageQuestion.limit)
            XCTAssertLessThan(started.duration(to: .now), .seconds(3))
        }
        let last = try await page.ask(.name("The very last"))
        XCTAssertTrue(last.contains("Element: <button id=\"last\">"), last)
    }
}
