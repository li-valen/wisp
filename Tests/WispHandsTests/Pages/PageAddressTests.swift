import XCTest
@testable import WispHandsCore

/// What is taken out of addresses. `PageScriptTests` has the script do the same with the same table, which is why this stands here.
final class PageAddressTests: XCTestCase {
    /// How an address is written in a page, and what may be left of it.
    static let table = [
        // One-time codes and PINs are short.
        ("/x?otp=493817", "/x?otp=…"), ("/x?pin=4711&page=2", "/x?pin=…&page=2"), ("/x?pass=hunter2", "/x?pass=…"), ("/x?pwd=a1B2c3", "/x?pwd=…"),
        ("/x?user_pin=1", "/x?user_pin=…"), ("/x?sid=77#top", "/x?sid=…#top"),
        // These are mostly harmless when they are short.
        ("/x?state=ny&code=de&key=c", "/x?state=ny&code=de&key=c"), ("/invite?code=AB12CD34", "/invite?code=…"),
        // An address inside an address.
        ("/go?next=https%3A%2F%2Fapp.example%2Freset%3Ftoken%3Dabcd1234", "/go?next=https%3A%2F%2Fapp.example%2Freset%3Ftoken%3D…"),
        ("/go?next=%2Fa%3Fotp%3d493817%26b%3d2", "/go?next=%2Fa%3Fotp%3d…%26b%3d2"),
        ("https://anna:geheim@mail.example/x?access_token=abc", "https://mail.example/x?access_token=…"),
        ("https://mail.example/reset/9fK2mQ7xZ1pL4vR8tY3wB6nC5dH0jS", "https://mail.example/reset/…"),
        ("/help/iphone15promax2024?ref=foot&q=red%20lamp", "/help/iphone15promax2024?ref=foot&q=red%20lamp"),
    ]

    func testWhatIsTakenOut() {
        for (address, expected) in Self.table { XCTAssertEqual(PageAddress.clean(address), expected) }
    }

    /// Host and path, whatever way a browser has of writing the rest.
    func testWhichPageItIs() {
        for (address, mark) in [
            ("https://shop.example/help/start?a=1#b", "shop.example/help/start"), ("http://localhost:3000/", "localhost:3000/"),
            ("https://a.example/caf%C3%A9/x", "a.example/caf/x"), ("https://a.example/café/x", "a.example/caf/x"),
            ("file:///Users/anna/test.html", "/Users/anna/test.html"), ("", ""),
        ] { XCTAssertEqual(PageAddress.mark(of: address), mark, address) }
    }
}
