import XCTest
@testable import WispCore

final class ServerAddressTests: XCTestCase {
    func testWhatIsLeftOutIsFilledIn() throws {
        XCTAssertEqual(try ServerAddress("localhost:1234").url.absoluteString, "http://localhost:1234/v1")
        XCTAssertEqual(try ServerAddress(" https://Models.Example.com/v1/ ").url.absoluteString, "https://models.example.com/v1")
        XCTAssertEqual(try ServerAddress("models.example.com/api/v2").url.absoluteString, "https://models.example.com/api/v2")
        XCTAssertEqual(try ServerAddress("https://example.com/v1/chat/completions").url.absoluteString, "https://example.com/v1")
        XCTAssertEqual(try ServerAddress("http://[::1]:8080/v1").place, "http://[::1]:8080")
    }

    func testOnlyThisMacGoesWithoutEncryption() throws {
        for local in ["http://localhost:1", "http://127.0.0.1:1", "http://[::1]:1"] { XCTAssertTrue(try ServerAddress(local).isOnThisMac, local) }
        for bad in ["http://example.com", "http://192.168.1.4:1234", "http://localhost.example.com", "http://127.0.0.1.example.com", "http://mac.local:1234"] {
            XCTAssertThrowsError(try ServerAddress(bad), bad) { XCTAssertEqual($0 as? ServerAddress.Problem, .notEncrypted) }
        }
    }

    func testOtherAddressesAreTurnedDown() {
        for bad in ["", "  ", "ftp://example.com", "https://", "https://name:word@example.com", "http://localhost@example.com/v1", "https://example.com/v1?key=1", "https://example.com/#a", "file:///etc/hosts"] {
            XCTAssertThrowsError(try ServerAddress(bad), bad)
        }
    }

    func testItCoversItsOwnHostAndNoOther() throws {
        let address = try ServerAddress("https://example.com/v1")
        func covers(_ text: String) -> Bool { address.covers(URL(string: text)) }
        XCTAssertTrue(covers("https://example.com/v1/models"))
        XCTAssertTrue(covers("https://example.com:443/v1/models"))
        for other in ["http://example.com/v1", "https://example.com:8443/v1", "https://a.example.com/v1", "https://example.org/v1"] { XCTAssertFalse(covers(other), other) }
        XCTAssertFalse(address.covers(nil))
    }

    func testEveryReadyMadeAddressIsOne() throws {
        for provider in OtherProvider.allCases where provider != .own {
            let address = try XCTUnwrap(provider.address, provider.name)
            XCTAssertEqual(address.isOnThisMac, provider == .ollama || provider == .lmStudio)
        }
        XCTAssertNil(OtherProvider.own.address)
    }
}
