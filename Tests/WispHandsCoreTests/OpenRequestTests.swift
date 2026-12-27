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
            "file:///etc/hosts", "javascript:alert(1)", "ftp://example.com", "x-apple.systempreferences:com.apple", "https:",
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
