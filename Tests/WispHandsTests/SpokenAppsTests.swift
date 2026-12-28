import WispHandsCore
import XCTest
@testable import WispHands

/// Which words in a sentence name an app. The apps are made up, and so are their folders.
@MainActor
final class SpokenAppsTests: XCTestCase {
    private var folder = URL(filePath: "/")

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "wisp-names-\(UUID().uuidString)")
        for name in ["Mail", "Google Chrome", "Visual Studio Code", "Time Machine", "Image Capture", "Android Studio"] {
            let contents = folder.appending(path: "\(name).app/Contents")
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            let info = ["CFBundleIdentifier": "test.\(name.filter { $0 != " " })", "CFBundlePackageType": "APPL"]
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: contents.appending(path: "Info.plist"))
        }
    }

    override func tearDown() async throws { try FileManager.default.removeItem(at: folder) }

    private func app(_ name: String, running: [AppFinder.App] = []) -> FrontApp? {
        SpokenApps(finder: AppFinder(directories: [folder], running: { running })).app(called: name)
    }

    func testAnAppIsFoundByTheNamePeopleUse() {
        XCTAssertEqual(app("mail"), FrontApp(name: "Mail", bundleID: "test.Mail"))
        XCTAssertEqual(app("Chrome")?.bundleID, "test.GoogleChrome")
        XCTAssertEqual(app("google chrome")?.name, "Google Chrome")
        XCTAssertEqual(app("VS Code")?.name, "Visual Studio Code")
        XCTAssertEqual(app("time machine")?.name, "Time Machine")
    }

    func testAWordOfANameIsNoApp() {
        for word in ["time", "studio", "image", "code", "French", "general", "", "class I"] { XCTAssertNil(app(word), word) }
    }

    func testARunningAppCanHaveAnotherNameThanItsFile() {
        let running = [
            AppFinder.App(url: folder.appending(path: "Visual Studio Code.app"), bundleID: "test.VSCode", shownName: "Code"),
            AppFinder.App(url: URL(filePath: "/Applications/WhatsApp.app"), bundleID: "net.whatsapp", shownName: "\u{200E}WhatsApp"),
        ]
        XCTAssertEqual(app("code", running: running), FrontApp(name: "Code", bundleID: "test.VSCode"))
        XCTAssertEqual(app("whatsapp", running: running), FrontApp(name: "WhatsApp", bundleID: "net.whatsapp"))
    }

    /// The real folders of this Mac are only read.
    func testItTakesNoLongerThanAPause() {
        let time = ContinuousClock().measure {
            let apps = SpokenApps(finder: AppFinder(running: { [] }))
            for name in ["an app that nobody has", "app that nobody", "app that", "app"] { XCTAssertNil(apps.app(called: name)) }
        }
        XCTAssertLessThan(time, .milliseconds(250))
        print("Looked for four names in \(time)")
    }
}
