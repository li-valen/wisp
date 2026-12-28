import XCTest
@testable import WispHandsCore

final class OpenRequestTests: XCTestCase {
    private func link(_ text: String) throws -> OpenRequest { .link(try XCTUnwrap(URL(string: text))) }

    func testReadsWebAndMailAddresses() throws {
        for address in [
            "https://example.com/a?b=c#d", "HTTP://example.com:8080", "mailto:ann@example.com?subject=Hi&body=There",
        ] {
            XCTAssertEqual(try OpenRequest.reading(" \(address) "), try link(address))
        }
        XCTAssertNoThrow(try OpenRequest.reading("https://example.com/search?q=müsli mit milch"))
    }

    func testRefusesOtherAddresses() {
        let refused = [
            "file:///etc/hosts", "javascript:alert(1)", "ftp://example.com", "https:",
            "https://", "https:///path", "https://ann@example.com", "https://ann:secret@example.com", "https://@example.com",
            "https://good.example\\@bad.example", "https://exa%20mple.com", "localhost:3000", "https://example.com/\u{7}",
            "mailto:ann@example.com?attach=/etc/hosts", "https://example.com/" + String(repeating: "a", count: 2_000),
        ]
        for address in refused {
            XCTAssertThrowsError(try OpenRequest.reading(address), address) {
                XCTAssertEqual($0 as? HandsFailure, .refusedAddress, address)
            }
        }
    }

    /// Claude knows them by heart, and it saves the way through the list.
    func testReadsPagesOfTheSystemSettings() throws {
        for page in ["com.apple.Sound-Settings.extension", "com.apple.settings.PrivacySecurity.extension?Privacy_Camera"] {
            let address = "x-apple.systempreferences:" + page
            XCTAssertEqual(try OpenRequest.reading(address), try link(address))
            XCTAssertTrue(HandCommand.open(address).opensApp, "It stays behind if it is only needed")
        }
        for page in ["", "//com.apple.Sound", "com.apple.Sound?a=b", "com.apple.Sound?a?b", "com.apple.Sound#x", "../com.apple", "com apple"] {
            XCTAssertThrowsError(try OpenRequest.reading("x-apple.systempreferences:" + page), page)
        }
        XCTAssertFalse(HandCommand.open("https://example.com").opensApp)
    }

    func testReadsFolders() throws {
        let folders = [
            "Downloads": "~/Downloads", "documents folder": "~/Documents", "~/Work": "~/Work", "/Users": "/Users",
            "Music folder": "~/Music", "Home folder": "~", "~": "~",
        ]
        for (name, path) in folders { XCTAssertEqual(try OpenRequest.reading(name), .folder(path), name) }
    }

    func testEverythingElseIsAnApp() throws {
        for name in ["Notes", "Music", "Home", "Visual Studio Code", "com.apple.Notes", "Work folder"] {
            XCTAssertEqual(try OpenRequest.reading(" \(name)\n"), .app(name))
        }
        XCTAssertThrowsError(try OpenRequest.reading("  ")) { XCTAssertEqual($0 as? HandsFailure, .noSuchApp) }
    }
}
