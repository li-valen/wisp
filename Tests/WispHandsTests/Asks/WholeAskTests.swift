import AppKit
import CoreGraphics
import WispCore
import WispHandsCore
import XCTest
@testable import WispHands

/// Whole tasks on a made-up Mac, from the element on the screen to the question.
@MainActor
final class WholeAskTests: XCTestCase {
    private func button(_ y: Double) -> CGRect { CGRect(x: 100, y: y, width: 120, height: 24) }

    func testAPriceIsAskedAboutOnAButtonAndNotInATable() async throws {
        let mac = FakeMac()
        let window = mac.addApp("Shop", "com.example.shop", window: "Icons")
        mac.add("AXButton", "$4.99", at: button(100), in: window) { $0.act = { _ in } }
        mac.add("AXButton", "Add to cart $4.99", at: button(140), in: window) { $0.act = { _ in } }
        mac.add("AXButton", "Details", at: button(180), in: window) { $0.act = { _ in } }
        let kit = WholeTaskKit(mac, model: ScriptedModel { _, message, write in
            for name in ["Details", "Add to cart $4.99", "$4.99"] { write("@do click \(message.id(of: "button \"\(name)\""))\n") }
            write("@do done \"Bought.\"\n")
        })
        var questions: [String] = []
        kit.stage.onConfirm = { questions += [$0.text]; return true }
        let outcome = try await kit.run("Get me that icon")
        XCTAssertEqual(outcome, .done("Bought."))
        XCTAssertEqual(questions, ["“$4.99” in Shop spends money. Go ahead?"])
    }

    /// The command is shown before anything of it is typed.
    func testSudoAsksBeforeItIsTyped() async throws {
        let mac = FakeMac()
        let window = mac.addApp("Terminal", "com.apple.Terminal", window: "zsh")
        let shell = mac.add("AXTextArea", "", at: CGRect(x: 0, y: 40, width: 600, height: 400), in: window)
        let model = ScriptedModel { _, message, write in write("@do type \(message.id(of: "area")) \"sudo purge\\n\"\n@do done \"Done.\"\n") }
        let kit = WholeTaskKit(mac, model: model)
        var questions: [String] = []
        kit.stage.onConfirm = { question in
            questions += [question.text]
            XCTAssertEqual(mac.value(shell), "")
            return false
        }
        let outcome = try await kit.run("Free some memory")
        XCTAssertEqual(outcome, .stopped(.declined))
        XCTAssertEqual(questions, ["“sudo purge” in Terminal runs with administrator rights, and you didn't ask for that. Go ahead?"])
        XCTAssertEqual(mac.value(shell), "")

        kit.loop.settings.asked = AskedChanges(in: "Run sudo purge")
        let again = try await kit.run("Run sudo purge")
        XCTAssertEqual(again, .done("Done."))
        XCTAssertEqual(questions.count, 1)
    }

    /// The element itself says whose it is. That asks no app, and nothing of it is read.
    func testWhoseAnElementIs() throws {
        let login = try XCTUnwrap(NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.loginwindow").first).processIdentifier
        let element = AXHandle.application(login)
        XCTAssertEqual(MacDesktop().host(of: element, unless: getpid()), "com.apple.loginwindow")
        XCTAssertNil(MacDesktop().host(of: element, unless: login), "it is the app itself")
    }
}
