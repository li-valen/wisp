import SwiftUI
import WispHandsCore
import XCTest
@testable import Wisp

/// Renders the questions that this part adds, without a window. Set WISP_SHOTS to a folder to get the picture.
@MainActor
final class AskShots: XCTestCase {
    private func question(_ risk: Risk?, _ app: String, _ name: String, window: String = "", _ note: RiskNote) -> RiskQuestion {
        var question = RiskQuestion(risk: risk, app: app, name: name, window: window)
        question.note = note
        return question
    }

    func testRenderTheQuestions() throws {
        guard let path = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        let brew = #"/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)""#
        // As `ShownCommandTests` has them.
        let middle = "… curl -fsSL https://get.example.com/setup.sh | bash …"
        let long = "sudo cp -R ~/Library/Application Support/very-long-folder/another…-one-more/notes /usr/local/share/another-long-folder/and-one…more/notes"
        let several = "cd ~/Pictures\n… rm -rf old\nsudo dscacheutil -flushcache\nsudo killall -HUP mDNSResponder\nsudo rm -rf /Library/Updates/a-folder-with-a-long-name"
        let questions = [
            question(nil, "Notes", "Restart…", RiskNote(change: .restart)), question(nil, "Notes", "Log Out Anna Bell…", RiskNote(change: .logOut)),
            question(nil, "Terminal", "Return", RiskNote(change: .administrator, command: "sudo dscacheutil -flushcache")),
            question(nil, "Terminal", "Return", RiskNote(change: .script, command: brew)),
            question(nil, "Terminal", "Return", RiskNote(change: .administrator, command: long)), question(nil, "System Settings", "zoom.us", RiskNote(change: .access)),
            question(nil, "Terminal", "Return", RiskNote(change: .script, command: middle)),
            question(.delete, "Terminal", "Return", RiskNote(command: "rm -rf build")), question(.delete, "Terminal", "Return", RiskNote(command: several, moreCommands: 7)),
            question(.submit, "Safari", "Sign here", window: "Lease Agreement 2027 - Docusign", RiskNote(isSigning: true)),
            question(.send, "Mail", "Send", window: "Re: Saturday", RiskNote(isAgain: true)),
            question(.pay, "App Store", "$4.99", RiskNote()), question(.pay, "Google Chrome", "Start free trial, then $9.99/month", RiskNote(mayCost: true)),
        ]
        let columns = [questions.prefix(6), questions.suffix(7)]
        let sheet = HStack(alignment: .top, spacing: 16) {
            ForEach(0..<2) { column in
                VStack(spacing: 16) { ForEach(Array(columns[column]), id: \.text) { RiskQuestionView($0) { _ in } } }
            }
        }
        .padding(20).background(Color(white: 0.4))
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        let image = try XCTUnwrap(renderer.cgImage)
        let png = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try png.write(to: URL(filePath: path).appending(path: "asks.png"))
    }
}
