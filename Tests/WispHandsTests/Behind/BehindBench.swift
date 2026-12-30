import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// One step in a window of Mail, which the person has left: they write in Pages.
final class BehindBench: @unchecked Sendable {
    let mac = FakeMac(), done = CallNotes()
    let mail: MacNode, letter: MacNode
    private let reader: ElementReader<FakeMac>, hands: MacHands<FakeMac>

    init(app: String = "Mail", _ bundleID: String = "com.apple.mail") {
        mail = mac.addApp(app, bundleID, window: "Inbox")
        letter = mac.add("AXTextArea", "Letter", at: Self.row(200), in: mac.addApp("Pages", "com.apple.iWork.Pages", window: "Letter"))
        mac.putFocus(on: letter)
        let reader = ElementReader(desktop: mac, waking: mac)
        self.reader = reader
        hands = MacHands(
            desktop: mac, node: { await reader.node(for: $0) }, apps: mac, fronts: mac.fronts, lender: mac.lender, waking: mac, pauseInputMethod: { nil }
        )
    }

    static func row(_ y: Double) -> CGRect { CGRect(x: 100, y: y, width: 300, height: 24) }
    static let one = HandTarget.element(ElementID(1))

    /// An item that does something about the app or its window, which can be seen.
    @discardableResult
    func item(_ title: String, _ shortcut: String? = nil, in menu: String = "File", isForApp: Bool = true, shows: Bool = true) -> MacNode {
        mac.addItem(title, shortcut.flatMap(KeyChord.init(parsing:)), to: menu, isForApp: isForApp) { [mail, done] mac in
            done.all.append(title)
            if shows { mac.change(mail) { $0.title += "." } }
        }
    }

    /// Claude sees Mail, and then the person goes to Pages.
    func begin(meanwhile: () -> Void = {}) async throws {
        mac.bringUp(mail.id)
        let list = try await reader.preview(isNew: true)
        await reader.adopt(list)
        await reader.work(in: list.app)
        mac.personGoes(to: "Pages")
        mac.personRests()
        meanwhile()
    }

    @discardableResult
    func perform(_ command: HandCommand, mayTakeFront: Bool = false) async throws -> Aim {
        let aim = try await reader.aim(command, on: [FakeMac.screen])
        _ = try await hands.perform(command, aim: aim, mayTakeFront: mayTakeFront, through: InputGate(poster: mac))
        return aim
    }

    func press(_ shortcut: String, times: Int = 1, mayTakeFront: Bool = false) async throws {
        try await perform(.key(try XCTUnwrap(KeyChord(parsing: shortcut)), times: times), mayTakeFront: mayTakeFront)
    }

    func assertFails<Failure: Error & Equatable>(with expected: Failure, _ message: String = "", line: UInt = #line, _ work: () async throws -> Void) async {
        do {
            try await work()
            XCTFail("it was done \(message)", line: line)
        } catch { XCTAssertEqual(error as? Failure, expected, "\(error) \(message)", line: line) }
    }

    func assertNothingMoved(line: UInt = #line) {
        XCTAssertEqual(mac.frontName, "Pages", line: line)
        XCTAssertEqual(mac.loans, [], line: line)
        XCTAssertEqual(mac.posted, [], line: line)
        XCTAssertEqual(mac.value(letter), "", line: line)
    }
}
