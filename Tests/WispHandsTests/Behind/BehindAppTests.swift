import AppKit
import WispHandsCore
import XCTest
@testable import WispHands

/// The real reader and hands in a window of an app of our own, behind all others: scripts/behind-app.swift. Left out unless somebody names the built app, and
/// without the Accessibility permission, which nobody is asked for:
///
///     WISP_BEHIND_APP=/tmp/behind-app swift test --filter BehindAppTests
///
/// Nothing is posted to the screen and no front is borrowed: the hands never may, and the poster throws. A dialog of the app brings it forward for a moment, as in
/// many apps, and then the front has to be given back.
final class BehindAppTests: XCTestCase {
    private struct ToTheAppOnly: EventPosting {
        struct NotAllowed: Error {}
        let poster: EventPoster, app: pid_t

        func post(_ event: InputEvent) throws { throw NotAllowed() }
        func post(_ event: InputEvent, to target: EventTarget) throws {
            guard case let .process(process) = target, process.pid == app else { throw NotAllowed() }
            try poster.post(event, to: target)
        }
    }

    private var process = Process(), output = Pipe()
    private var front: pid_t?
    private let desktop = MacDesktop()

    override func setUp() async throws {
        guard let path = ProcessInfo.processInfo.environment["WISP_BEHIND_APP"] else { throw XCTSkip("no app is named") }
        guard AXIsProcessTrusted() else { throw XCTSkip("no Accessibility permission") }
        front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        process.executableURL = URL(fileURLWithPath: path)
        process.standardOutput = output
        try process.run()
        XCTAssertTrue(String(decoding: output.fileHandleForReading.availableData, as: UTF8.self).contains("ready"))
    }

    override func tearDown() async throws {
        guard process.isRunning else { return }
        XCTAssertNotEqual(NSWorkspace.shared.frontmostApplication?.processIdentifier, process.processIdentifier)
        process.terminate()
        process.waitUntilExit()
        let said = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        if said.contains("came forward") { print("\(name): its app has come forward by itself and gone back") }
    }

    private struct Bench {
        let reader: ElementReader<MacDesktop>, hands: MacHands<MacDesktop>, gate: InputGate, screens: [ScreenFrame]

        func perform(_ command: HandCommand) async throws {
            let aim = try await reader.aim(command, on: screens)
            _ = try await hands.perform(command, aim: aim, mayTakeFront: false, through: gate)
        }

        func press(_ shortcut: String) async throws { try await perform(.key(try XCTUnwrap(KeyChord(parsing: shortcut)))) }
        func click(_ kind: ElementKind, _ name: String, _ click: ClickKind = .single) async throws { try await perform(.click(.element(try await id(kind, name)), click)) }
        func type(_ text: String, _ kind: ElementKind, _ name: String) async throws { try await perform(.type(text: text, into: .element(try await id(kind, name)))) }

        private func id(_ kind: ElementKind, _ name: String) async throws -> ElementID {
            let list = try await reader.preview(isNew: false)
            await reader.adopt(list)
            let found = list.elements.first { $0.kind == kind && $0.name == name }
            return try XCTUnwrap(found, "\(list.elements.map { "\($0.kind) \($0.name)" })").id
        }
    }

    @MainActor
    private func bench() async throws -> Bench {
        let pid = process.processIdentifier, root = AXHandle.application(pid)
        let window = try XCTUnwrap(try MacDesktop.windows(root).first { AXValues.text(try $0.value(of: kAXTitleAttribute)) == "Task" })
        let desktop = desktop, reader = ElementReader(desktop: desktop)
        desktop.work(in: FrontApp(name: "Behind", bundleID: "", pid: pid, windowNumber: WindowCalls.number(of: window.element)), window: window)
        let hands = MacHands(
            desktop: desktop, node: { await reader.node(for: $0) }, apps: AppLauncher(), fronts: .live, pauseInputMethod: { nil }
        )
        let poster = ToTheAppOnly(poster: try EventPoster(layout: KeyboardLayout(), person: PersonWatch.live()), app: pid)
        let screens = desktop.screens().enumerated().map { ScreenFrame(number: $0 + 1, pixelWidth: Int($1.width), pixelHeight: Int($1.height), frame: $1) }
        return Bench(reader: reader, hands: hands, gate: InputGate(poster: poster), screens: screens)
    }

    private func assertTitle(_ title: String, line: UInt = #line) throws {
        XCTAssertEqual(try desktop.frontApp()?.window, title, line: line)
        XCTAssertEqual(NSWorkspace.shared.frontmostApplication.map { $0.processIdentifier != process.processIdentifier }, true, line: line)
    }

    private func assertFails<Failure: Error & Equatable>(with expected: Failure, line: UInt = #line, _ work: () async throws -> Void) async {
        do {
            try await work()
            XCTFail("it was done", line: line)
        } catch { XCTAssertEqual(error as? Failure, expected, "\(error)", line: line) }
    }

    func testMenusAndShortcuts() async throws {
        let bench = try await bench()
        XCTAssertEqual(try desktop.sight(), .behind)
        try await bench.press("cmd+d")
        try assertTitle("Did app")
        try await bench.press("cmd+l")
        try assertTitle("Did late")
        try await bench.perform(.menu(["File", "Mark App"]))
        try assertTitle("Did app")
        await assertFails(with: NeedsHands()) { try await bench.press("cmd+t") }
        await assertFails(with: NeedsHands()) { try await bench.perform(.menu(["File", "Mark Window"])) }
        await assertFails(with: NeedsHands()) { try await bench.press("cmd+e") }
        await assertFails(with: HandsFailure.unseen) { try await bench.press("cmd+k") }
        try assertTitle("Did app")
    }

    func testADialogOpensAndTheFrontIsGivenBack() async throws {
        let bench = try await bench()
        try await bench.press("cmd+y")
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(NSWorkspace.shared.frontmostApplication?.processIdentifier, front)
        try await bench.click(.button, "Yes")
        try await Task.sleep(for: .milliseconds(300))
        try assertTitle("Did yes")
    }

    func testADoubleClick() async throws {
        let bench = try await bench()
        try await bench.click(.button, "Offer.pdf", .double)
        try assertTitle("Did open")
    }

    func testNumbersRowsAndText() async throws {
        let bench = try await bench()
        try await bench.type("7", .slider, "Volume")
        try assertTitle("Did slide 7")
        try await bench.type("3", .stepper, "Copies")
        try assertTitle("Did step 3")
        try await bench.click(.row, "Beta")
        try await bench.type("New\n", .field, "Name")
        try await Task.sleep(for: .milliseconds(200))
        try assertTitle("Did confirm New")
    }
}
