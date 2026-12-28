import HeadStartCore
import XCTest
@testable import WispHandsCore

/// "Open Notes", "switch to Safari", "open github.com", "open YouTube", "open my Projects folder". The Mac is made up.
final class OpenWordsTests: XCTestCase {
    static let names = OpenNames(
        apps: {
            [
                ("Notes", true), ("Google Chrome", true), ("Safari", false), ("Visual Studio Code", false), ("TextEdit", false), ("VoiceMemos", false),
                ("Voice Memos", false), ("zoom.us", false), ("Pages Creator Studio", false), ("QuickTime Player", false), ("Music", false), ("Home", false),
                ("System Settings", false), ("Microsoft Word", false), ("Image Capture", false), ("Time Machine", false), ("微信", false), ("GitHub Desktop", false),
            ].map { AppName(name: $0, isRunning: $1) }
        },
        folders: { [.init(name: "Projects", path: "~/Projects"), .init(name: "math 12-Notes", path: "~/math 12-Notes"), .init(name: "Music", path: "~/Music")] }
    )

    private func address(_ sentence: String, isSpoken: Bool = true) -> String? {
        OpenWords.wish(in: sentence, isSpoken: isSpoken, among: Self.names)?.address
    }

    // MARK: - Apps

    func testAnAppIsFoundByWhatPeopleCallIt() {
        for (sentence, app) in [
            ("Open Notes", "Notes"), ("Open Notes.", "Notes"), ("please open the Notes app", "Notes"), ("Can you open Notes for me?", "Notes"), ("Hey Wisp, open Notes now", "Notes"),
            ("Switch to Safari", "Safari"), ("switch over to Notes", "Notes"), ("launch Safari", "Safari"), ("start up QuickTime", "QuickTime Player"), ("Open up Chrome, please.", "Google Chrome"),
            ("open VS Code", "Visual Studio Code"), ("open vscode", "Visual Studio Code"), ("open text edit", "TextEdit"), ("open Voice Memos", "Voice Memos"),
            ("open Zoom", "zoom.us"), ("open zoom.us", "zoom.us"), ("open Pages", "Pages Creator Studio"), ("open Word", "Microsoft Word"), ("öffne Notes", "Notes"),
            ("open system settings", "System Settings"), ("open Music", "Music"), ("open Home", "Home"), ("bring up Notes", "Notes"), ("打开微信", "微信"),
        ] {
            XCTAssertEqual(address(sentence), app + ".app", sentence)
        }
        XCTAssertEqual(OpenWords.wish(in: "open notes", isSpoken: true, among: Self.names)?.app?.isRunning, true)
        XCTAssertEqual(OpenWords.wish(in: "open safari", isSpoken: true, among: Self.names)?.app?.isRunning, false)
    }

    /// The early opening of an app and this one never mean two different apps.
    func testItAgreesWithTheAppThatComesForwardEarly() {
        for sentence in ["open Notes", "please switch to Chrome", "open the Safari app", "launch word", "打开微信", "open Notes for this", "open Notes tomorrow", "do not open Notes"] {
            let early = ClearlyNamedApp.only(in: sentence, among: Self.names.apps()).map { $0.name + ".app" }
            XCTAssertEqual(early, address(sentence), sentence)
        }
        XCTAssertNil(ClearlyNamedApp.only(in: "open Notes and write a list", among: Self.names.apps()))
    }

    // MARK: - Pages

    func testAKnownSiteOrAnAddress() {
        for (sentence, page) in [
            ("open YouTube", "https://youtube.com"), ("Open you tube.", "https://youtube.com"), ("open the GitHub website", "https://github.com"), ("open GitHub", "https://github.com"),
            ("go to Gmail", "https://mail.google.com"), ("open Google Docs", "https://docs.google.com"), ("open github.com", "https://github.com"), ("Open Amazon.com.", "https://amazon.com"),
            ("go to news.ycombinator.com", "https://news.ycombinator.com"), ("open example dot org", "https://example.org"), ("take me to Wikipedia", "https://wikipedia.org"),
        ] {
            XCTAssertEqual(address(sentence), page, sentence)
        }
        for (sentence, page) in [
            ("open github.com/farzaa/Clicky", "https://github.com/farzaa/Clicky"), ("Open https://en.wikipedia.org/wiki/Inc. please", "https://en.wikipedia.org/wiki/Inc."),
            ("open mailto:anna@example.com?subject=Hi", "mailto:anna@example.com?subject=Hi"), ("open https://a.org/?q=1&b=2", "https://a.org/?q=1&b=2"), ("open example.com!", "https://example.com"),
        ] {
            XCTAssertEqual(address(sentence, isSpoken: false), page, sentence)
        }
    }

    /// "Open the GitHub page" while looking at a project means the page of that project.
    func testThePageOfSomethingIsNotTheFrontPageOfASite() {
        for sentence in ["open the GitHub page", "Go to the GitHub page.", "open the Wikipedia page", "open the Instagram page", "open my GitHub page", "open GitHub page", "open the Google Docs web page"] {
            XCTAssertNil(address(sentence), sentence)
            XCTAssertFalse(OpenWords.mayBecomeWish(sentence, among: Self.names), "\(sentence): Claude can begin early")
        }
        for (sentence, page) in [("open the GitHub homepage", "https://github.com"), ("open my GitHub", "https://github.com"), ("open the github.com page", "https://github.com"), ("open the Wikipedia site", "https://wikipedia.org")] {
            XCTAssertEqual(address(sentence), page, sentence)
            XCTAssertTrue(OpenWords.mayBecomeWish(sentence, among: Self.names), sentence)
        }
    }

    func testNoOtherAddressIsOpened() {
        for sentence in [
            "open file:///etc/passwd", "open javascript:alert(1)", "open https://user:pass@example.com", "open mailto:a@b.com?attach=/etc/passwd", "open readme.md", "open main.py", "open node.js",
            "open note: buy milk", "open two.com three.com",
        ] {
            XCTAssertNil(address(sentence, isSpoken: false), sentence)
        }
    }

    // MARK: - Folders

    func testTheUsualFoldersAndThoseAtHome() {
        for (sentence, folder) in [
            ("open Downloads", "~/Downloads"), ("Open my downloads folder.", "~/Downloads"), ("open the desktop", "~/Desktop"), ("open applications", "/Applications"),
            ("open my Projects folder", "~/Projects"), ("open the math 12 notes folder", "~/math 12-Notes"), ("open the music folder", "~/Music"), ("open my home folder", "~"),
        ] {
            XCTAssertEqual(address(sentence), folder, sentence)
        }
        for (sentence, folder) in [("open ~/Projects/Wisp", "~/Projects/Wisp"), ("open the /Applications folder", "/Applications")] { XCTAssertEqual(address(sentence, isSpoken: false), folder, sentence) }
        for sentence in ["launch ~/Projects", "open the ~/Projects website", "open my Projects", "open the taxes folder", "switch to Downloads", "launch the Projects folder"] { XCTAssertNil(address(sentence), sentence) }
    }

    // MARK: - Everything else is for Claude

    func testWhatIsNoNameIsForClaude() {
        for sentence in [
            "Open the settings", "open settings", "Open the settings and turn on dark mode", "Open notes and write a list", "open it", "open this", "open a new note", "open the file", "open", "open the",
            "Open the login flow", "open mail from Anna", "How do I open Notes", "open image", "open time", "switch to dark mode", "switch to the next window", "open Notes in full screen",
            "go to the settings", "go to Notes", "go to the top", "start the timer", "start music", "open the second link", "open notes then Safari", "open two Notes", "don't open Notes", "open Notes tomorrow",
            "Open the first email and reply", "bring up the menu", "What is Notes", "Notes", "",
        ] {
            XCTAssertNil(address(sentence), sentence)
        }
    }

    /// macOS has apps with the names of ordinary things.
    func testAThingOnTheScreenIsNoApp() {
        let names = OpenNames(apps: { ["Preview", "Screenshot", "Home", "Calculator"].map { AppName(name: $0, isRunning: false) } }, folders: { [] })
        let found = ["open the preview", "open the screenshot", "open the home", "open Preview", "open the preview app", "open the calculator"].map { OpenWords.wish(in: $0, isSpoken: true, among: names)?.name }
        XCTAssertEqual(found, [nil, nil, nil, "Preview", "Preview", "Calculator"])
    }

    /// The panel below in Cursor, the messages in Slack, the notes of a lecture on its page.
    func testAPartOfAWindowIsNoApp() {
        let apps = ["Terminal", "Messages", "Photos", "Contacts", "Passwords", "Books", "Shortcuts", "Cursor", "Mail", "Notes"]
        let names = OpenNames(apps: { apps.map { AppName(name: $0, isRunning: true) } }, folders: { [] })
        for app in apps {
            let found = ["open the \(app.lowercased())", "open \(app)", "open the \(app) app", "open my \(app)"].map { OpenWords.wish(in: $0, isSpoken: true, among: names)?.name }
            XCTAssertEqual(found, [nil, app, app, app])
        }
    }

    /// Two apps that fit are for Claude, who sees which one is meant.
    func testTwoAppsThatFitAreForClaude() {
        let names = OpenNames(apps: { ["Google Meet", "Microsoft Meet"].map { AppName(name: $0, isRunning: false) } }, folders: { [] })
        XCTAssertNil(OpenWords.wish(in: "open meet", isSpoken: true, among: names))
        XCTAssertEqual(OpenWords.wish(in: "open google meet", isSpoken: true, among: names)?.name, "Google Meet")
    }

    func testAnAppComesBeforeASiteAndAFolderOfItsName() {
        let names = OpenNames(apps: { ["YouTube", "Downloads", "Slack.com"].map { AppName(name: $0, isRunning: false) } }, folders: { [] })
        let addresses = ["open YouTube", "open Downloads", "open slack.com"].map { OpenWords.wish(in: $0, isSpoken: true, among: names)?.address }
        XCTAssertEqual(addresses, ["YouTube.app", "Downloads.app", "Slack.com.app"])
        XCTAssertEqual(OpenWords.wish(in: "open the YouTube website", isSpoken: true, among: names)?.address, "https://youtube.com")
        XCTAssertEqual(OpenWords.wish(in: "open the downloads folder", isSpoken: true, among: names)?.address, "~/Downloads")
    }

    /// What it hands over has to mean the same to whoever opens it.
    func testEveryAddressIsReadAsWhatItIs() throws {
        for site in KnownSites.all {
            guard case .link = try OpenRequest.reading(site.address) else { return XCTFail(site.address) }
        }
        XCTAssertEqual(try OpenRequest.reading("Documents.app"), .app("Documents.app"))
        XCTAssertNil(try OpenRequest.site(named: "zoom.us.app"))
        XCTAssertEqual(try OpenRequest.reading("~/math 12-Notes"), .folder("~/math 12-Notes"))
    }

    // MARK: - Half a sentence

    func testEveryBeginningIsNoticed() {
        for sentence in [
            "Open Notes please", "Can you open the Notes app for me", "switch over to Safari", "open Visual Studio Code", "launch QuickTime Player", "open text edit", "open my Projects folder",
            "open the math 12 notes folder", "Open YouTube", "go to google maps", "open the GitHub website please", "take me to stack overflow", "bring up Notes", "open Voice Memos thank you",
        ] {
            XCTAssertNotNil(address(sentence), sentence)
            let words = sentence.split(separator: " ")
            for count in 0 ... words.count {
                let soFar = words.prefix(count).joined(separator: " ")
                XCTAssertTrue(OpenWords.mayBecomeWish(soFar, among: Self.names), "“\(soFar)” of “\(sentence)”")
            }
        }
    }

    func testOtherQuestionsAreNotHeldUp() {
        for sentence in [
            "Open notes and write", "Open Safari and go to the news", "open the settings", "What is Notes", "How do I open this", "open the second link", "go to the settings", "switch to dark mode",
            "Open the login flow", "What does this button do", "Start the recording", "Bring back the kernel board", "open the project timeline", "Take me through this proof",
        ] {
            XCTAssertFalse(OpenWords.mayBecomeWish(sentence, among: Self.names), sentence)
        }
    }

    /// Nobody looks for apps or folders because of a question that opens nothing.
    func testOnlyASentenceThatOpensSomethingAsksForNames() {
        var asked = 0
        let names = OpenNames(apps: { asked += 1; return [] }, folders: { asked += 1; return [] })
        for sentence in ["What does this open", "Scroll down", "Why is the kernel a subspace of the domain", "Type open Notes", ""] {
            XCTAssertNil(OpenWords.wish(in: sentence, isSpoken: true, among: names))
            _ = OpenWords.mayBecomeWish(sentence, among: names)
        }
        XCTAssertEqual(asked, 0)
        XCTAssertTrue(OpenWords.mayBecomeWish("open example dot", among: names), "com")
    }
}
