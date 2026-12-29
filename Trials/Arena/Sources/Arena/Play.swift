import CoreGraphics
import Foundation
import LiveWatchCore
@testable import ReflexCore
@testable import WispHandsCore

/// Carries out Claude's lines one after the other: a reflex with Wisp's own code, and the few plain steps that come beside it in the simplest way.
final class Play: @unchecked Sendable {
    struct Step: Encodable {
        let step: String, came: Double
        var begun = 0.0, first: Double?, last: Double?, ended = 0.0, clicks = 0, keys = 0, end = "", note = "", says: String?
    }
    struct Control: Decodable { let kind: String, name: String, x: Int, y: Int, w: Int, h: Int, isFocused: Bool }
    struct Controls: Decodable { let controls: [Control] }

    static let area = PixelRect(x: 0, y: 120, width: Chrome.size.width, height: Chrome.size.height - 120)
    static let screen = ScreenFrame(
        number: 1, pixelWidth: Chrome.size.width, pixelHeight: Chrome.size.height,
        frame: CGRect(x: 0, y: 0, width: Chrome.size.width, height: Chrome.size.height)
    )
    let chrome: Chrome, eyes: ChromeEyes, input: ChromeInput, gate: InputGate, clock = WallClock()
    private let reflexes: Reflexes, script: String
    private var seen: HandsPicture?, list = ElementList(app: nil, elements: []), controls: [Control] = []
    private(set) var steps: [Step] = []
    /// A menu of its own is not to be had without a window, so a pop-up is only given the focus and takes the letters like that.
    private var isMenuOpen = false

    /// - Parameter script: Lists the controls of the page.
    init(_ chrome: Chrome, script: String) {
        (self.chrome, self.script) = (chrome, script)
        (eyes, input) = (ChromeEyes(chrome, frame: Self.area), ChromeInput(chrome))
        gate = InputGate(poster: input)
        reflexes = Reflexes(opener: ChromeOpener(area: Self.area, eyes: eyes), reader: PictureReader(VisionReader()), clock: clock)
    }

    /// A picture and the list of controls for Claude, and from now on what the pixels of a program mean.
    func look(_ picture: URL, _ list: URL) throws {
        guard let data = chrome.picture(), let text = chrome.value(script) else { throw Chrome.Trouble(what: "no picture") }
        try data.write(to: picture)
        try Data(text.utf8).write(to: list)
        controls = try JSONDecoder().decode(Controls.self, from: Data(text.utf8)).controls
        (seen, self.list) = (HandsPicture(jpeg: data, label: "", screen: Self.screen), Self.list(controls))
        reflexes.getReady(for: ScreenLook(pictures: seen.map { [$0] } ?? [], screens: [Self.screen], list: self.list))
    }

    private static let app = FrontApp(name: "Google Chrome", bundleID: "com.google.Chrome", window: "Quickfire", frame: screen.frame)

    static func list(_ controls: [Control]) -> ElementList {
        ElementList(app: app, elements: controls.enumerated().map { index, one in
            ScreenElement(
                id: ElementID(index + 5), kind: ElementKind(rawValue: one.kind) ?? .button, name: one.name, states: one.isFocused ? [.focused] : [],
                frame: CGRect(x: one.x - one.w / 2, y: one.y - one.h / 2, width: one.w, height: one.h)
            )
        })
    }

    private static func controls(_ chrome: Chrome, _ script: String) -> [Control] {
        chrome.value(script).flatMap { try? JSONDecoder().decode(Controls.self, from: Data($0.utf8)) }?.controls ?? []
    }

    func carryOut(_ line: String) {
        let before = input.presses.count
        var step = Step(step: line, came: clock.now())
        step.begun = clock.now()
        let mark = StepMark.ofThisLaunch
        if let order = ReflexOrder(line: "\(mark.text) \(line)", mark: mark) { run(order, &step) } else { step.end = plain(line, &step) }
        let made = input.presses.dropFirst(before)
        (step.first, step.last, step.ended) = (made.first?.at, made.last?.at, clock.now())
        (step.clicks, step.keys) = (made.filter { $0.what == "click" }.count, made.filter { $0.what != "click" }.count)
        steps.append(step)
    }

    /// As in the app, with the same guards: only the pictures, the clicks and the list come from the page.
    private func run(_ order: ReflexOrder, _ step: inout Step) {
        let (chrome, script, reflexes) = (chrome, script, reflexes), place = ReflexPlace(app: Self.app, screen: Self.screen, seen: seen, list: list)
        let way = ReflexWay(gate: gate, rest: HandsRest(), list: { Self.list(Self.controls(chrome, script)) }, keysRefused: { presses in
            let focus = Self.controls(chrome, script).first(where: \.isFocused)
            guard presses, let focus else { return nil }
            let context = ActionContext(app: Self.app, kind: ElementKind(rawValue: focus.kind), name: focus.name)
            return ReflexGuard.refusal(ofPressing: KeyChord(.named(.enter)), in: context, hasTyped: true)
        })
        let report = Self.wait { await reflexes.run(order, at: place, way) }
        (step.end, step.note) = ("\(report.end)", report.note)
        if case let .finished(words?) = report.end { step.says = words }
    }

    private static func wait(_ work: @escaping @Sendable () async -> ReflexReport) -> ReflexReport {
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var report = ReflexReport(end: .stopped)
        Task.detached(priority: .userInitiated) { report = await work(); done.signal() }
        done.wait()
        return report
    }

    // MARK: - Clicks and keys of plain steps

    private func click(_ x: Int, _ y: Int) throws {
        let point = CGPoint(x: x, y: y)
        for event in [InputEvent.move(to: point), .buttonDown(.left, at: point), .buttonUp(.left, at: point)] { try gate.post(event) }
    }

    private func press(_ chord: KeyChord) throws { for event in [InputEvent.keyDown(chord), .keyUp(chord)] { try gate.post(event) } }

    // MARK: - Plain steps

    private func plain(_ line: String, _ step: inout Step) -> String {
        let parts = line.split(separator: " ", maxSplits: 1).map(String.init), rest = parts.count > 1 ? parts[1] : ""
        do {
            switch parts.first ?? "" {
            case "click":
                isMenuOpen = control(rest)?.kind == "popup"
                if isMenuOpen, let control = control(rest) { try focus(control); return "done" }
                guard let place = place(rest) else { return "no place" }
                try click(place.x, place.y)
                Thread.sleep(forTimeInterval: 0.05)
            case "type":
                if rest.first != "\"", let control = control(rest) { try focus(control) }
                guard let said = Self.quoted(rest) else { return "no text" }
                if let control = control(rest) { isMenuOpen = control.kind == "popup" }
                // Return in an open menu takes what is chosen, and does not reach the form.
                let text = isMenuOpen && said.hasSuffix("\n") ? String(said.dropLast()) : said
                isMenuOpen = false
                for part in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                    if part.offset > 0 { try press(KeyChord(.named(.enter))) }
                    if !part.element.isEmpty { try gate.post(.text(String(part.element))) }
                }
                // What a script of ours does next would otherwise overtake the letters.
                chrome.call("Input.dispatchKeyEvent", ["type": "keyUp", "key": "Shift"])
            case "key": if let chord = KeyChord(parsing: rest) { try press(chord) }
            case "wait": Thread.sleep(forTimeInterval: min(Double(rest) ?? 0.3, 10))
            case "done": step.says = Self.quoted(rest)
            case "look": break
            default: return "unknown"
            }
        } catch { return "\(error)" }
        return "done"
    }

    /// A pop-up is only given the focus: then it takes the first letters of what is typed, as it does for Wisp.
    private func focus(_ control: Control) throws {
        guard control.kind == "popup" else { return try click(control.x, control.y) }
        chrome.call("Runtime.evaluate", ["expression": "document.elementFromPoint(\(control.x),\(control.y)).focus()"])
    }

    /// The browser's own four controls come first in the list.
    private func control(_ words: String) -> Control? {
        guard words.first == "e", let number = Int(words.dropFirst().prefix { $0.isNumber }), controls.indices.contains(number - 5) else { return nil }
        return controls[number - 5]
    }

    private func place(_ words: String) -> (x: Int, y: Int)? {
        if let control = control(words) { return (control.x, control.y) }
        if words.first == "\"", let name = Self.quoted(words), let control = controls.first(where: { $0.name == name }) { return (control.x, control.y) }
        let numbers = words.split(separator: " ").prefix(2).compactMap { Int($0) }
        return numbers.count == 2 ? (numbers[0], numbers[1]) : nil
    }

    private static func quoted(_ words: String) -> String? {
        guard let start = words.firstIndex(of: "\""), let end = words.lastIndex(of: "\""), start < end else { return nil }
        return words[words.index(after: start)..<end].replacingOccurrences(of: "\\n", with: "\n").replacingOccurrences(of: "\\\"", with: "\"")
    }
}
