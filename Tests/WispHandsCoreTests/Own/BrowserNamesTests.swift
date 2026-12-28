import XCTest
import WispHandsCore

/// The names are those of Freefall's `tests/test_instant_browser_only.py`.
final class BrowserNamesTests: XCTestCase {
    func testBrowsersAreKnownByTheirNames() {
        for name in [
            "Safari", "Safari Technology Preview", "Google Chrome", "Google Chrome Canary", "Chromium", "Firefox", "Firefox Developer Edition", "firefox",
            "Microsoft Edge", "Arc", "Brave Browser", "Opera", "Vivaldi", "Orion", "Zen", "Tor Browser", "Mullvad Browser", "LibreWolf", "Floorp", "Waterfox",
        ] {
            XCTAssertTrue(BrowserNames.contains(name), name)
        }
    }

    func testAnAppThatOnlyBeginsLikeOneIsNone() {
        for name in ["Tor", "Tor Browser Launcher", "Mullvad VPN", "Xcode", "Mail", "Visual Studio Code", "Cursor", "Finder", "Arcade", "Safaris", ""] {
            XCTAssertFalse(BrowserNames.contains(name), name)
        }
    }
}
