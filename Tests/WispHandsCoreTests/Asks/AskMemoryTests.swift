import CoreGraphics
import WispCore
import XCTest
@testable import WispHandsCore

/// What one yes is good for: the same document, the same message, the same downloaded script.
@MainActor
final class AskMemoryTests: XCTestCase {
    /// What is asked in a task with these steps. "click 1 1" finds the first of these things, "click 2 2" the second, and keys and text go into the last one.
    private func questions(_ steps: [String], in things: [ActionContext], asked words: String = "") async throws -> [RiskQuestion] {
        let kit = LoopKit()
        let listing = ScriptedListing { command, _ in
            switch command {
            case let .click(.pixel(pixel), _), let .drag(.pixel(pixel), _): Aim(point: .zero, context: things[Int(pixel.x) - 1])
            case .menu: Aim(context: ActionContext(app: things[0].app, kind: .item, name: "Paste"))
            default: Aim(context: things[things.count - 1])
            }
        }
        var settings = HandsSettings()
        settings.asked = AskedChanges(in: words)
        let reply = (steps.map { "@do " + $0 } + ["@do done \"Done.\""]).joined(separator: "\n")
        let outcome = try await kit.loop(ScriptedBrain([reply]), listing: listing, settings: settings).run()
        XCTAssertEqual(outcome, .done("Done."), "\(steps)")
        return kit.stage.questions
    }

    // MARK: - Signatures

    private func place(_ title: String, _ name: String = "Sign here", kind: ElementKind = .button) -> ActionContext {
        ActionContext(app: AskKit.app("Safari", "com.apple.Safari", window: title), kind: kind, name: name)
    }

    func testAnotherDocumentIsAnotherSignature() async throws {
        for (one, two) in [
            ("Lease 2026.pdf - Docusign", "Lease 2027.pdf - Docusign"), ("Contract (1).pdf", "Contract (2).pdf"), ("Lease.pdf", "NDA.pdf"), ("Lease.pdf - Docusign", ""), ("", ""),
            ("Docusign", "Lease.pdf - Docusign"),
        ] {
            let asked = try await questions(["click 1 1", "click 2 2"], in: [place(one), place(two)])
            XCTAssertEqual(asked.count, 2, "\(one) | \(two)")
        }
    }

    /// The last button hands the document in. Whatever is signed then is another one, also if the page has the same title.
    func testAFinishedDocumentIsOver() async throws {
        for title in ["Docusign", "Lease.pdf - Docusign"] {
            for last in ["Finish", "Submit", "Done", "Finish signing", "Sign and finish"] {
                let asked = try await questions(["click 1 1", "click 1 1", "click 2 2", "click 1 1"], in: [place(title), place(title, last)])
                XCTAssertEqual(asked.map(\.name), ["Sign here", "Sign here"], "\(title) \(last)")
            }
        }
        let all = try await questions(["click 1 1", "click 1 1"], in: [place("Lease.pdf", "Finish signing")])
        XCTAssertEqual(all.count, 2, "the yes was for the end of the first one")
    }

    func testTheTitleOfTheServiceAloneNamesNoDocument() async throws {
        let page = [place("Docusign", "Sign"), place("Docusign", "Lease 2027.pdf", kind: .link), place("Docusign")]
        let list = try await questions(["click 1 1", "click 1 1"], in: page)
        XCTAssertEqual(list.count, 2, "a list of documents has one beside each")
        for opening in ["click 2 2", "open \"Notes\"", "key cmd+l"] {
            let opened = try await questions(["click 3 3", opening, "click 3 3"], in: page)
            XCTAssertEqual(opened.count, 2, opening)
        }
        let one = try await questions(["click 1 1", "click 3 3", "scroll down", "key tab", "click 3 3", "wait 0", "click 3 3"], in: page)
        XCTAssertEqual(one.count, 1, "the places of one document, one after the other")
    }

    // MARK: - The same again

    private let slack = AskKit.app("Slack", window: "Anna - Slack")

    func testANewTextIsNotTheSameAgain() async throws {
        let things = [("Send", ElementKind.button), ("Paste", .item), ("smile", .cell), ("Open", .button), ("Message to Anna", .area)].map { ActionContext(app: slack, kind: $1, name: $0) }
        for new in ["key cmd+v", "menu \"Edit > Paste\"", "type \"More\"", "click 2 2", "click 3 3", "click 4 4", "drag 2 2 3 3", "key up"] {
            let asked = try await questions(["type \"Hi\\n\"", new, "key return"], in: things)
            XCTAssertEqual(asked.map(\.note.isAgain), [false, false], new)
        }
        for same in ["wait 0", "scroll down", "key escape"] {
            let asked = try await questions(["type \"Hi\\n\"", same, "key return"], in: things)
            XCTAssertEqual(asked.map(\.note.isAgain), [false, true], same)
        }
        let twice = try await questions(["click 1 1", "click 1 1", "click 1 1"], in: things)
        XCTAssertEqual(twice.map(\.note.isAgain), [false, true, true])
    }

    // MARK: - A script that was saved first

    private func commands(_ lines: [String], asked words: String = "") async throws -> [String] {
        try await questions(lines.map { "type \"\($0)\\n\"" }, in: [ActionContext(app: AskKit.terminal, kind: .area)], asked: words).map(\.note.command)
    }

    func testAScriptThatWasSavedBeforeIsStillFromTheInternet() async throws {
        let save = "curl -fsSLo setup.sh https://x.example/setup.sh"
        for later in ["bash setup.sh", "sh ./setup.sh --yes", "chmod +x setup.sh && ./setup.sh"] {
            let found = try await commands([save, "ls", later])
            XCTAssertEqual(found.count, 1, later)
            XCTAssertTrue(found.first?.contains("https://x.example/setup.sh") ?? false, "whose it is stood in the line before: \(found)")
        }
        let install = "curl -fsSLo install.sh https://bun.sh/install"
        let wanted = try await commands([install, "bash install.sh"], asked: "Install Bun")
        XCTAssertEqual(wanted, [])
        let other = try await commands([save, "bash build.sh", "cat setup.sh", "curl -O https://x.example/data.zip", "unzip data.zip"])
        XCTAssertEqual(other, [])
    }
}
