import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

final class MacHandsTests: XCTestCase {
    private let bench = HandsTestBench()
    private let one = HandTarget.element(ElementID(1))
    private let click: [InputEvent] = [
        .move(to: HandsTestBench.point), .buttonDown(.left, at: HandsTestBench.point), .buttonUp(.left, at: HandsTestBench.point),
    ]

    private func place(_ node: HandsTestNode) -> HandsTestNode {
        bench.nodes[1] = node
        bench.desktop.top = node
        return node
    }

    // MARK: - Click

    func testAButtonIsPressedWithoutTheMouse() async throws {
        let button = place(HandsTestNode("AXButton"))
        button.onPress = {}
        try await bench.perform(.click(one))
        XCTAssertEqual(button.presses, 1)
        XCTAssertEqual(bench.poster.events, [])
    }

    func testAnAppThatIsBusyWithThePressGotIt() async throws {
        let button = place(HandsTestNode("AXButton", "Export…"))
        button.onPress = { throw AccessError.busy }
        try await bench.perform(.click(one))
        XCTAssertEqual(button.presses, 1)
        XCTAssertEqual(bench.poster.events, [])
    }

    func testAButtonThatTakesNoPressIsClicked() async throws {
        let label = HandsTestNode("AXStaticText")
        let button = HandsTestNode("AXButton", children: [label])
        bench.nodes[1] = button
        bench.desktop.top = label
        try await bench.perform(.click(one))
        XCTAssertEqual(bench.poster.events, click)
    }

    func testAPressThatFailedInAnUnclearWayIsNotRepeatedWithTheMouse() async {
        let button = place(HandsTestNode("AXButton"))
        button.onPress = { throw AccessError.other(code: -25200) }
        let events = await bench.assertFails(.click(one), HandsFailure.system("accessibility error -25200"))
        XCTAssertEqual(events, [])
        XCTAssertEqual(button.presses, 1)
    }

    func testAFieldARowAndAPopUpAreClickedBecauseAPressWouldNotDoTheSame() async throws {
        for role in ["AXTextField", "AXRow", "AXPopUpButton"] {
            let bench = HandsTestBench()
            let node = HandsTestNode(role)
            node.onPress = {}
            bench.nodes[1] = node
            bench.desktop.top = node
            try await bench.perform(.click(one))
            XCTAssertEqual(bench.poster.events, click, role)
            XCTAssertEqual(node.presses, 0, role)
        }
    }

    func testNothingIsClickedThroughSomethingThatCoversIt() async {
        bench.nodes[1] = HandsTestNode("AXRow")
        bench.desktop.top = HandsTestNode("AXWindow")
        for kind in ClickKind.allCases {
            let events = await bench.assertFails(.click(one, kind), HandsFailure.covered)
            XCTAssertEqual(events, [])
        }
        let events = await bench.assertFails(.drag(from: one, to: one), HandsFailure.covered)
        XCTAssertEqual(events, [])
    }

    func testACoveredRowThatTakesAPressIsPressed() async throws {
        let row = HandsTestNode("AXRow")
        row.onPress = {}
        bench.nodes[1] = row
        bench.desktop.top = HandsTestNode("AXWindow")
        try await bench.perform(.click(one))
        XCTAssertEqual(row.presses, 1)
        XCTAssertEqual(bench.poster.events, [])
    }

    func testTheWindowAroundItDoesNotCoverIt() async throws {
        let row = HandsTestNode("AXRow")
        bench.nodes[1] = row
        bench.desktop.top = HandsTestNode("AXWindow", children: [HandsTestNode("AXTable", children: [row])])
        try await bench.perform(.click(one, .right))
        XCTAssertEqual(bench.poster.events.count, 3)
    }

    func testDimmedGoneAndOutOfSightFail() async {
        let button = place(HandsTestNode("AXButton"))
        button.isEnabled = false
        await bench.assertFails(.click(one), HandsFailure.dimmed)
        XCTAssertEqual(button.presses, 0)
        await bench.assertFails(.click(.element(ElementID(9))), HandsFailure.gone)
        let events = await bench.assertFails(.click(.pixel(PicturePixel(x: 1, y: 1))), point: nil, HandsFailure.offScreen)
        XCTAssertEqual(events, [])
    }

    func testAPasswordFieldCanBeClickedButIsNeverRead() async throws {
        let field = place(HandsTestNode("AXTextField", "PIN", subrole: "AXSecureTextField"))
        try await bench.perform(.click(one))
        XCTAssertEqual(bench.poster.events, click)
        XCTAssertFalse(field.wasAskedForDetails)
    }

    // MARK: - Keys

    func testLettersAndPastingStayOutOfAPasswordField() async throws {
        bench.desktop.focus = HandsTestNode("AXSecureTextField")
        for chord in [KeyChord(.character("a")), KeyChord(.named(.space)), KeyChord(.character("v"), .command)] {
            let events = await bench.assertFails(.key(chord), HandsFailure.passwordField)
            XCTAssertEqual(events, [])
        }
        for chord in [KeyChord(.named(.enter)), KeyChord(.named(.tab)), KeyChord(.character("l"), .command)] {
            try await bench.perform(.key(chord))
            XCTAssertEqual(bench.poster.pressed.last, chord)
        }
    }

    func testAKeyDoesNotGoToAnotherApp() async {
        for app in [nil, FrontApp(name: "Mail", bundleID: "com.apple.mail")] {
            bench.desktop.app = app
            let events = await bench.assertFails(.key(KeyChord(.named(.enter))), HandsFailure.noFocus)
            XCTAssertEqual(events, [])
        }
    }

    // MARK: - Menus

    private func menuBar(save: HandsTestNode) -> HandsTestNode {
        let export = HandsTestNode("AXMenuItem", "Export as", children: [
            HandsTestNode("AXMenu", children: [HandsTestNode("AXMenuItem", "PDF…"), HandsTestNode("AXMenuItem", "Text")]),
        ])
        return HandsTestNode("AXMenuBar", children: [
            HandsTestNode("AXMenuBarItem", "Apple"),
            HandsTestNode("AXMenuBarItem", "File", children: [
                HandsTestNode("AXMenu", children: [
                    HandsTestNode("AXMenuItem", "New"), HandsTestNode("AXMenuItem"), save, export,
                ]),
            ]),
        ])
    }

    func testAMenuItemIsPressedWithoutOpeningTheMenu() async throws {
        let save = HandsTestNode("AXMenuItem", "Save…")
        save.onPress = {}
        bench.desktop.bar = menuBar(save: save)
        try await bench.perform(.menu(["file", "Save"]))
        XCTAssertEqual(save.presses, 1)
        XCTAssertEqual(bench.poster.events, [])
    }

    func testFindsAnItemInAMenuInsideAMenu() async throws {
        let bar = menuBar(save: HandsTestNode("AXMenuItem", "Save"))
        let pdf = bar.children[1].children[0].children[3].children[0].children[0]
        pdf.onPress = { throw AccessError.busy }
        bench.desktop.bar = bar
        try await bench.perform(.menu(["File", "Export as", "PDF"]))
        XCTAssertEqual(pdf.presses, 1)
    }

    func testAMissingOrDimmedMenuItemFails() async {
        let save = HandsTestNode("AXMenuItem", "Save")
        save.isEnabled = false
        await bench.assertFails(.menu(["File"]), HandsFailure.noSuchMenu)
        bench.desktop.bar = menuBar(save: save)
        await bench.assertFails(.menu(["File", "Print"]), HandsFailure.noSuchMenu)
        await bench.assertFails(.menu(["File", "Save"]), HandsFailure.dimmed)
        bench.desktop.app = FrontApp(name: "Mail", bundleID: "com.apple.mail")
        await bench.assertFails(.menu(["File", "New"]), HandsFailure.gone)
        XCTAssertEqual(save.presses, 0)
    }

    // MARK: - With the real reader

    func testActsOnTheElementsTheReaderHasListed() async throws {
        let place = CGRect(x: 10, y: 10, width: 80, height: 20)
        let button = HandsTestNode("AXButton", "New Note", frame: place)
        let row = HandsTestNode("AXRow", "Monday", frame: place.offsetBy(dx: 0, dy: 40))
        let desktop = bench.desktop
        button.onPress = {}
        desktop.window = HandsTestNode("AXWindow", frame: CGRect(x: 0, y: 0, width: 400, height: 300), children: [button, row])
        desktop.top = row
        let reader = ElementReader(desktop: desktop)
        let hands = MacHands(desktop: desktop, node: { await reader.node(for: $0) }, apps: bench.apps, pauseInputMethod: { nil })
        let screen = ScreenFrame(
            number: 1, pixelWidth: 400, pixelHeight: 300, frame: CGRect(x: 0, y: 0, width: 400, height: 300)
        )
        let list = try await reader.read()
        XCTAssertEqual(list.elements.map(\.name), ["New Note", "Monday"])
        for element in list.elements {
            let command = HandCommand.click(.element(element.id))
            let aim = try await reader.aim(command, on: [screen])
            _ = try await hands.perform(command, aim: aim, through: bench.gate)
        }
        XCTAssertEqual(button.presses, 1)
        XCTAssertEqual(bench.poster.events.first, .move(to: CGPoint(x: 50, y: 60)))
        XCTAssertEqual(bench.poster.events.count, 3)
    }

    // MARK: - The rest

    func testAppsAndAddressesAreOpenedByTheLauncher() async throws {
        try await bench.perform(.open("Notes"))
        try await bench.perform(.open("~/Work"))
        try await bench.perform(.focus(app: "Mail"))
        await bench.assertFails(.open("file:///etc/hosts"), HandsFailure.refusedAddress)
        XCTAssertEqual(bench.apps.opened, [.app("Notes"), .folder("~/Work")])
        XCTAssertEqual(bench.apps.focused, ["Mail"])
    }

    func testNothingHappensOnceStopped() async throws {
        let button = place(HandsTestNode("AXButton"))
        button.onPress = {}
        try bench.gate.stop(.escape)
        let commands: [HandCommand] = [
            .click(one), .type(text: "x"), .key(KeyChord(.named(.enter))), .open("Notes"), .menu(["File"]), .scroll(.down),
        ]
        for command in commands {
            let events = await bench.assertFails(command, HandsStopped(reason: .escape))
            XCTAssertEqual(events, [])
        }
        XCTAssertEqual(button.presses, 0)
        XCTAssertEqual(bench.apps.opened, [])
    }

    func testAStopIsTheReasonWhateverElseGoesWrongThen() async {
        let button = place(HandsTestNode("AXButton"))
        button.onPress = { [bench] in
            try bench.gate.stop(.mouse)
            throw AccessError.gone
        }
        await bench.assertFails(.click(one), HandsStopped(reason: .mouse))
    }

    func testStoppingADragTakesItBack() async {
        bench.onSleep = { [bench] in
            if bench.poster.events.count > 4 { try bench.gate.stop(.mouse) }
        }
        let target = HandTarget.pixel(PicturePixel(x: 1, y: 1))
        let events = await bench.assertFails(.drag(from: target, to: target), HandsStopped(reason: .mouse))
        XCTAssertEqual(events.suffix(2), [
            .drag(.left, to: HandsTestBench.point), .buttonUp(.left, at: HandsTestBench.point),
        ])
    }
}
