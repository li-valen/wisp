import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// Times how long saved answers take to show something, from the moment when Claude was asked. No window, no sound, and nobody is asked again.
///
///     WISP_INK=<folder> swift test --filter FirstInkReport
///
/// The folder has `answers.jsonl`, one object for each answer: "page" and "text", and "pieces", which says how many characters were there after how many
/// seconds. `shots/<page>.jpg` is the picture that it is about, and `shots/<page>.json` has the "controls" of that page, each with its frame "r".
/// Each answer runs through `Drawings` and the flight of the companion on a clock of its own. The voice is made up: `Talk`.
@MainActor
final class FirstInkReport: XCTestCase {
    private struct Saved: Decodable {
        let page: String, text: String, pieces: [[Double]]
    }

    private struct Controls: Decodable {
        struct Control: Decodable { let r: [CGFloat] }
        let controls: [Control]
    }

    func testReport() async throws {
        guard let folder = ProcessInfo.processInfo.environment["WISP_INK"].map({ URL(filePath: $0) }) else { throw XCTSkip("Set WISP_INK to a folder") }
        let lines = try String(contentsOf: folder.appending(path: "answers.jsonl"), encoding: .utf8).split(separator: "\n")
        var pages: [String: InkRun.Page] = [:], runs: [InkRun.Result] = []
        for line in lines {
            let saved = try JSONDecoder().decode(Saved.self, from: Data(line.utf8))
            if pages[saved.page] == nil { pages[saved.page] = try page(saved.page, in: folder) }
            let run = InkRun(try XCTUnwrap(pages[saved.page]))
            runs += [run.play(saved.text, pieces: saved.pieces.map { ($0[0], Int($0[1])) })]
        }
        for (name, some) in [("all", runs), ("a mark that waits for its sentence", runs.filter(\.hasWaited)), ("all others", runs.filter { !$0.hasWaited })] {
            print("INK \(name): \(some.count) answers, \(some.count { $0.ink == nil }) with nothing to see")
            Self.show("first line whole", some.map(\.line))
            Self.show("companion sets out", some.map(\.departure))
            Self.show("first ink", some.map(\.ink))
            Self.show("first words to the voice", some.map(\.words))
        }
    }

    private static func show(_ name: String, _ times: [Double?]) {
        let times = times.compactMap { $0 }.sorted()
        guard !times.isEmpty else { return }
        func part(_ share: Double) -> String { String(format: "%6.2f", times[min(times.count - 1, Int(Double(times.count) * share))]) }
        print("INK   \(name.padding(toLength: 26, withPad: " ", startingAt: 0))\(part(0.1))\(part(0.5))\(part(0.9))")
    }

    private func page(_ name: String, in folder: URL) throws -> InkRun.Page {
        let jpeg = try Data(contentsOf: folder.appending(path: "shots/\(name).jpg"))
        let image = try XCTUnwrap(NSBitmapImageRep(data: jpeg)), size = CGSize(width: image.pixelsWide, height: image.pixelsHigh)
        let picture = ScreenImage(jpeg: Data(), label: name, size: PixelSize(width: image.pixelsWide, height: image.pixelsHigh))
        let controls = try JSONDecoder().decode(Controls.self, from: Data(contentsOf: folder.appending(path: "shots/\(name).json"))).controls
        return InkRun.Page(
            picture: picture, texture: ScreenTexture(data: jpeg, size: size), words: ScreenReader.words(on: ScreenImage(jpeg: jpeg, label: name, size: picture.size)),
            controls: controls.map { CGRect(x: $0.r[0], y: size.height - $0.r[1] - $0.r[3], width: $0.r[2], height: $0.r[3]) }
        )
    }
}

/// One answer on a clock of its own.
@MainActor
final class InkRun {
    struct Page {
        let picture: ScreenImage, texture: ScreenTexture?, words: ReadPage?
        /// On the desktop.
        let controls: [CGRect]
        var size: CGSize { CGSize(width: picture.size.width, height: picture.size.height) }
    }

    /// All in seconds after Claude was asked.
    struct Result {
        var line: Double?, departure: Double?, ink: Double?, words: Double?
        /// The first thing was there, and had to wait for the words that are said with it.
        var hasWaited = false
    }

    /// The first sound of a sentence comes so long after it, and so many letters are said in a second.
    private enum Talk { static let start = 0.2, speed = 14.5, breath = 0.28 }
    private static let frame = 1.0 / 60, look = 0.04

    private let origin = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private let drawings: Drawings, page: Page, home: CGPoint
    private(set) var time = 0.0
    private(set) var companion: CompanionMotion
    private var nextLook: Double?, draft = ReplyDraft(question: "")
    private var said: [(end: Double, start: Double, letters: Int)] = [], letters = 0
    private var result = Result()

    init(_ page: Page) {
        self.page = page
        let display = Display(frame: CGRect(origin: .zero, size: page.size), visibleFrame: CGRect(origin: .zero, size: page.size))
        let pointer = CGPoint(x: page.size.width / 2, y: page.size.height / 2)
        drawings = Drawings(displays: { [display] }, pointer: { pointer })
        home = CompanionMotion.home(beside: pointer, in: display.frame)
        companion = .resting(at: home)
        drawings.now = { [weak self, origin] in origin.addingTimeInterval(self?.time ?? 0) }
        drawings.voice = { [weak self] in self?.place ?? 0 }
        drawings.keeper.fit = { MarkFit(controls: page.controls, window: display.frame) }
        drawings.onDraw = { [weak self] in self?.draw($0) ?? 0 }
        drawings.onSetOut = { [weak self] in self?.setOut(on: $0) }
        drawings.onPoint = { [weak self] in self?.point(at: $0) }
        _ = drawings.begin(question: "", on: [CapturedScreen(image: page.picture, displayFrame: display.frame, hasCursor: true)], isDrawing: true)
        // The words were read while Claude thought, which takes longer.
        drawings.screens = drawings.screens.map { $0.with(texture: page.texture) }
        drawings.answer.reading.pages = page.words.map { [1: $0] } ?? [:]
    }

    /// - Parameter pieces: How much of the text was there, and when.
    func play(_ text: String, pieces: [(time: Double, count: Int)]) -> Result {
        var arrived = text.startIndex
        for piece in pieces {
            run(to: piece.time)
            let end = text.index(text.startIndex, offsetBy: piece.count, limitedBy: text.endIndex) ?? text.endIndex
            guard end > arrived else { continue }
            take(drawings.words(in: String(text[arrived ..< end])))
            drawings.wordsCame()
            arrived = end
        }
        take(drawings.finish())
        run(to: time + 12, isUntilInk: true)
        return result
    }

    private func take(_ words: String) {
        let (next, sentences) = draft.appending(words)
        draft = next
        sentences.forEach { sentence in
            result.words = result.words ?? time
            let start = max(time + Talk.start, (said.last?.end ?? 0) + Talk.breath)
            letters += sentence.letterCount
            said += [(start + Double(sentence.letterCount) / Talk.speed, start, letters)]
        }
        if result.line == nil, drawings.hasDrawn || drawings.hasPointed { result.line = time }
        if !drawings.answer.queue.isEmpty { nextLook = nextLook ?? time + Self.look }
        look()
    }

    private var place: Int { said.last { $0.start <= time }.map { time < $0.end ? $0.letters - 1 : $0.letters } ?? 0 }

    private func run(to end: Double, isUntilInk: Bool = false) {
        while time < end - 0.0001, !(isUntilInk && result.ink != nil) {
            let step = min(Self.frame, end - time)
            time += step
            companion = companion.advanced(by: step, home: home, isMotionReduced: false)
            if let due = nextLook, due <= time {
                drawings.tellNext()
                drawings.voiceMoved()
                nextLook = drawings.answer.queue.isEmpty ? nil : due + Self.look
            }
            look()
        }
    }

    /// Whether something can be seen by now.
    private func look() {
        if let job = drawings.answer.queue.waiting.first, result.ink == nil, drawings.isTooEarly(for: job) { result.hasWaited = true }
        guard result.ink == nil else { return }
        let pens = drawings.screens.flatMap(\.cues).compactMap { $0.pen?.start.timeIntervalSince(origin) }
        if let start = pens.min(), start <= time { result.ink = start }
        if !drawings.boards.isEmpty { result.ink = time }
        if case let .perched(perch) = companion.mode, perch.spot != nil { result.ink = time }
    }

    private func draw(_ job: PenJob) -> Double {
        result.departure = result.departure ?? time
        let next = companion.departing(toDraw: job, isMotionReduced: false)
        companion = next.motion
        return next.wait
    }

    private func setOut(on way: Drawings.Way) {
        result.departure = result.departure ?? time
        switch way {
        case let .drawing(job): companion = companion.settingOut(for: Perch(awaiting: job), within: job.limit, isMotionReduced: false)
        case let .pointing(target):
            let screen = CGRect(origin: .zero, size: page.size), place = CGPoint(x: target.x, y: page.size.height - target.y)
            companion = companion.settingOut(for: Perch(awaiting: place, on: screen), within: Drawings.pointTime, isMotionReduced: false)
        }
    }

    private func point(at target: PointTarget) {
        result.departure = result.departure ?? time
        let place = CGPoint(x: target.x, y: page.size.height - target.y)
        var perch = Perch(target: place, label: target.label, screen: CGRect(origin: .zero, size: page.size))
        perch.spot = place
        companion = companion.departing(toPoint: perch, within: Drawings.pointTime).motion
    }
}
