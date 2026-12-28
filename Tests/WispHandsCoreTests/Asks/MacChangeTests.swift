import XCTest
@testable import WispHandsCore

/// Restarting, logging out and the like, only where the Mac itself is meant.
final class MacChangeTests: XCTestCase {
    private let login = AskKit.app("loginwindow", "com.apple.loginwindow")
    private let notes = AskKit.app("Notes", "com.apple.Notes")

    private func changes(_ command: HandCommand, _ context: ActionContext = ActionContext(), typed: String = "") -> [MacChange] {
        RiskJudge.changes(by: command, in: context, typed: typed)
    }

    private func click(_ name: String, in app: FrontApp?, kind: ElementKind? = .button, dialog: String = "") -> [MacChange] {
        changes(.click(AskKit.target), ActionContext(app: app, kind: kind, name: name, dialog: dialog))
    }

    func testTheAppleMenu() {
        XCTAssertEqual(changes(.menu(["Apple", "Restart…"])), [.restart])
        XCTAssertEqual(changes(.menu(["Apple", "Shut"]), ActionContext(app: notes, kind: .item, name: "Shut Down…")), [.shutDown], "its full title")
        XCTAssertEqual(changes(.menu(["Apple", "Log Out Anna Bell…"])), [.logOut])
        for item in ["Sleep", "Lock Screen", "Force Quit…", "System Settings…", "About This Mac", "App Store…"] { XCTAssertEqual(changes(.menu(["Apple", item])), [], item) }
        XCTAssertEqual(changes(.menu(["Server", "Restart"])), [])
        XCTAssertEqual(changes(.menu(["Slack", "Log out"])), [])
        var item = ActionContext(app: notes, kind: .item, name: "Restart…")
        XCTAssertEqual(changes(.click(AskKit.target), item), [], "an item of the app")
        item.extras.isInAppleMenu = true
        XCTAssertEqual(changes(.click(AskKit.target), item), [.restart])
        XCTAssertEqual(changes(AskKit.key("return"), item), [.restart])
        XCTAssertEqual(changes(AskKit.key("down"), item), [])
    }

    func testTheWindowsOfMacOS() {
        for (name, change) in [("Restart", MacChange.restart), ("Shut Down", .shutDown), ("Log Out", .logOut), ("Neustart", .restart), ("Redémarrer", .restart), ("重新启动", .restart), ("Finalizar Sessão…", .logOut)] {
            XCTAssertEqual(click(name, in: login), [change], name)
        }
        XCTAssertEqual(click("Cancel", in: login), [])
        XCTAssertEqual(click("Restart Now", in: AskKit.app("System Settings", AskKit.settings)), [.restart])
        var over = ActionContext(app: notes, kind: .button, name: "Restart")
        XCTAssertEqual(changes(.click(AskKit.target), over), [])
        over.extras.host = "com.apple.loginwindow"
        XCTAssertEqual(changes(.click(AskKit.target), over), [.restart], "it lies over Notes")
        var asked = ActionContext(app: login)
        asked.defaultButton = "Restart"
        XCTAssertEqual(changes(AskKit.key("return"), asked), [.restart])
        XCTAssertEqual(changes(AskKit.key("escape"), asked), [])
    }

    /// "Restart" is a word of games, videos and servers, and everybody can log out of a page.
    func testTheSameWordsElsewhere() {
        let page = AskKit.app("Safari", "com.apple.Safari", window: "Chess")
        for name in ["Restart", "Restart Level", "Restart Game", "Reboot", "Shut Down", "Log Out", "Log out of all devices", "Abmelden"] {
            XCTAssertEqual(click(name, in: page), [], name)
            XCTAssertEqual(click(name, in: AskKit.app("Chess", "com.apple.Chess")), [], name)
        }
        XCTAssertEqual(click("Restart", in: page, dialog: "Restart your computer?"), [.restart])
        XCTAssertFalse(RiskJudge.needs(.click(AskKit.target), in: ActionContext(app: page, kind: .button, name: "Restart")).dialog, "a page is not asked for that")
        XCTAssertEqual(click("Restart", in: AskKit.app("Setup"), dialog: "You must restart your Mac to finish."), [.restart])
        XCTAssertEqual(click("重新启动", in: AskKit.app("Setup"), dialog: "您必须重新启动电脑才能完成安装。"), [.restart])
        XCTAssertEqual(click("Restart", in: AskKit.app("Game"), dialog: "Restart the level?"), [])
        // The button says nothing, and the question above it everything.
        for name in ["OK", "Yes", "Continue"] {
            XCTAssertEqual(click(name, in: AskKit.app("Setup"), dialog: "The update is ready. Do you want to restart your Mac now?"), [.restart], name)
            XCTAssertEqual(click(name, in: AskKit.app("Setup"), dialog: "Shut down the computer?"), [.shutDown], name)
            for dialog in ["Your Mac was restarted.", "Restart the level?", "Do you want to restart Setup?", "Don't restart your Mac during the update. Go on?", "Is this your Mac?", "Restart your Mac later. OK?"] {
                XCTAssertEqual(click(name, in: AskKit.app("Setup"), dialog: dialog), [], "\(name): \(dialog)")
            }
            XCTAssertEqual(click(name, in: page, dialog: "Restart your computer?"), [], "a page restarts nothing")
        }
        XCTAssertEqual(click("Later", in: AskKit.app("Setup"), dialog: "Do you want to restart your Mac now?"), [])
    }

    func testTheTerminal() {
        let terminal = ActionContext(app: AskKit.terminal, kind: .area)
        XCTAssertEqual(changes(.type(text: "sudo purge\n"), terminal), [.administrator])
        XCTAssertEqual(changes(.type(text: "sudo purge"), terminal), [], "not yet entered")
        XCTAssertEqual(changes(AskKit.key("return"), terminal, typed: "sudo purge"), [.administrator])
        XCTAssertEqual(changes(.type(text: "ls\nsudo reboot\n"), terminal), [.restart])
        var known = terminal
        known.line = "sudo purge"
        XCTAssertEqual(changes(AskKit.key("return"), known), [.administrator], "from the history")
        XCTAssertEqual(changes(.type(text: "Use sudo to install it.\nsudo is a command.\n"), ActionContext(app: notes, kind: .area)), [], "a text")
    }

    func testThePrivacySettings() {
        func turn(_ window: String, _ kind: ElementKind = .switch, _ id: String = AskKit.settings) -> [MacChange] {
            changes(.click(AskKit.target), ActionContext(app: AskKit.app("System Settings", id, window: window), kind: kind, name: "zoom.us"))
        }
        for window in ["Microphone", "Camera", "Accessibility", "Full Disk Access", "Files & Folders", "Screen & System Audio Recording", "Kamera", "Caméra", "录屏与系统录音"] { XCTAssertEqual(turn(window), [.access], window) }
        for window in ["Bluetooth", "Wi-Fi", "Focus", "Notifications", "Sound", "VoiceOver", "General", "Displays", "", "Privacy & Security"] { XCTAssertEqual(turn(window), [], window) }
        var page = ActionContext(app: AskKit.app("System Settings", AskKit.settings, window: "Microphone"), kind: .switch, name: "zoom.us")
        page.extras.host = "com.apple.settings.PrivacySecurity.extension"
        XCTAssertEqual(changes(.click(AskKit.target), page), [.access], "the page has a process of its own")
        XCTAssertEqual(turn("Microphone", .button), [])
        XCTAssertEqual(turn("Camera", .switch, "com.example.app"), [])
    }
}
