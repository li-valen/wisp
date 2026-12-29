import Combine
import SwiftUI
import WispCore
import WispSketch
import WispVisuals
import XCTest
@testable import Wisp
@testable import WispCanvas
@testable import WispPlayer

/// An answer as it would run over a picture of a screen, moment by moment and with no window. The marks, the pen, the companion and what
/// comes when are Wisp's own. Only the voice and the clock are made up.
@MainActor
final class AnswerFilm {
    struct Sentence {
        let words: String
        let start: Double
        let end: Double
        fileprivate let letters: ClosedRange<Int>
    }

    /// Letters and digits that a voice says in a second, and the breath between two sentences.
    private static let voiceSpeed = 14.5, breath = 0.28
    private static let frame = 1.0 / 60

    let sentences: [Sentence]
    let size: CGSize
    private let page: CGImage
    /// The size of the picture that the places in the answer are measured in.
    private let sent: PixelSize
    private let display: Display
    private let lines: [String]
    private let drawings: Drawings
    /// Where the pointer goes once the voice is done.
    private let goal: CGPoint
    private let origin = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private(set) var time = 0.0
    private var arrived = 0
    private var companion: CompanionMotion
    private var sway = EmberSway()
    private var layers: [UUID: (sheet: MarkSheet, motion: InkMotion)] = [:]
    private let isMotionReduced: Bool
    /// What stands beside the companion while Claude Code is answered. Nil for an answer to the person, which is said.
    private let task: SlipText?
    /// How long the voice of the whole answer takes.
    var length: Double { sentences.last?.end ?? 0 }

    /// - Parameters:
    ///   - answer: Draw lines and sentences, as Claude writes them. A sentence can begin with the second at which it is said, as in "[2.5] Here".
    ///   - width: How wide the screen is in points.
    ///   - sent: How wide the picture was that Claude saw. The places in the answer are its pixels. Nil if it was `page`.
    ///   - task: What Claude Code has asked, if the answer is for that.
    init(_ answer: String, over page: CGImage, width: CGFloat? = nil, sent: CGFloat? = nil, pointer: CGPoint = CGPoint(x: 260, y: 560), then later: CGPoint? = nil, isMotionReduced: Bool = false, for task: String? = nil) throws {
        self.page = page
        let pixels = sent ?? CGFloat(page.width)
        self.sent = PixelSize(width: Int(pixels), height: Int((pixels * CGFloat(page.height) / CGFloat(page.width)).rounded()))
        (self.isMotionReduced, self.task) = (isMotionReduced, task.flatMap { SlipText.task($0, for: "Claude Code") })
        size = CGSize(width: width ?? CGFloat(page.width), height: ((width ?? CGFloat(page.width)) * CGFloat(page.height) / CGFloat(page.width)).rounded())
        display = Display(frame: CGRect(origin: .zero, size: size), visibleFrame: CGRect(origin: .zero, size: size))
        (lines, sentences) = Self.read(answer)
        let (display, home) = (display, CGPoint(x: pointer.x, y: size.height - pointer.y))
        goal = later.map { [size] in CGPoint(x: $0.x, y: size.height - $0.y) } ?? home
        drawings = Drawings(displays: { [display] }, pointer: { home }, reader: { ScreenReader.words(on: $0) })
        companion = .resting(at: CompanionMotion.home(beside: home, in: display.frame))
        drawings.now = { [weak self, origin] in origin.addingTimeInterval(self?.time ?? 0) }  // it can outlive the film for a moment
        drawings.voice = { [weak self] in self?.place ?? 0 }
        let picture = ScreenImage(jpeg: try XCTUnwrap(NSBitmapImageRep(cgImage: page).representation(using: .jpeg, properties: [.compressionFactor: 0.9])), label: "Screen", size: self.sent)
        if self.task != nil { drawings.guestComes(Handover()) }
        _ = drawings.begin(question: "What is this?", on: [CapturedScreen(image: picture, displayFrame: display.frame, hasCursor: true)], isDrawing: true)
        drawings.onDraw = { [weak self] job in
            guard let self else { return 0 }
            let next = companion.departing(toDraw: job, isMotionReduced: isMotionReduced)
            companion = next.motion
            return next.wait
        }
        drawings.onSetOut = { [weak self] in self?.setOut(on: $0) }
        drawings.onCovered = { [weak self] in if let self { companion = companion.headingHome() } }
        drawings.onHurry = { [weak self] in self?.hurry(within: $0) }
        drawings.onPoint = { [weak self] in self?.point(at: $0) }
    }

    /// As in the app, the picture is looked at while Claude begins to write. Wait for it before the film runs.
    func getReady() async throws {
        while !drawings.answer.reading.unseen.isEmpty || !drawings.answer.reading.unread.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        // The ink of a note is worked out beside the voice, which here is faster than anything real.
        guard lines.contains(where: { line in ScreenNote.names.contains { line.hasPrefix("@" + $0) } }) else { return }
        while arrived < lines.count { arrive() }
        while drawings.screens.contains(where: { $0.notes.values.contains { $0.sheet == nil } }) { try await Task.sleep(for: .milliseconds(5)) }
    }

    private func arrive() {
        _ = drawings.words(in: lines[arrived] + "\n")
        arrived += 1
        if arrived == lines.count { _ = drawings.finish() }
    }

    private func hurry(within limit: TimeInterval) { companion = companion.hurrying(within: limit) }

    private func place(of target: PointTarget) -> CGPoint {
        CGPoint(x: target.x * size.width / CGFloat(sent.width), y: size.height - target.y * size.height / CGFloat(sent.height))
    }

    private func setOut(on way: Drawings.Way) {
        let (perch, limit) = switch way {
        case let .drawing(job): (Perch(awaiting: job), job.limit)
        case let .pointing(target): (Perch(awaiting: place(of: target), on: display.frame), Drawings.pointTime)
        }
        companion = companion.settingOut(for: perch, within: limit, isMotionReduced: isMotionReduced)
    }

    private func point(at target: PointTarget) {
        let place = place(of: target)
        var perch = Perch(target: place, label: target.label, screen: display.frame)
        (perch.spot, perch.tint) = (place, drawings.tint(at: place))
        companion = companion.departing(toPoint: perch, within: Drawings.pointTime).motion
    }

    private static func read(_ answer: String) -> (lines: [String], sentences: [Sentence]) {
        var (lines, sentences, letters, time) = ([String](), [Sentence](), 0, 0.35)
        for line in answer.split(separator: "\n").map({ $0.trimmingCharacters(in: .whitespaces) }) where !line.isEmpty {
            guard !line.hasPrefix("@") else { lines += [line]; continue }
            let timed = line.firstMatch(of: #/^\[([0-9.]+)\]\s*(.*)$/#), words = timed.map { String($0.2) } ?? line
            let start = timed.flatMap { Double($0.1) } ?? time, count = words.letterCount
            time = start + Double(count) / voiceSpeed
            sentences += [Sentence(words: words, start: start, end: time, letters: letters ... letters + max(count - 1, 0))]
            lines += [words]
            letters += count
            time += breath
        }
        return (lines, sentences)
    }

    /// How far the voice is, as `Speaker.place` tells it.
    private var place: Int {
        sentences.last { $0.start <= time }.map { time < $0.end ? $0.letters.upperBound : $0.letters.upperBound + 1 } ?? 0
    }

    // MARK: Going on

    func run(to end: Double) {
        while time < end - 0.0001 {
            let step = min(Self.frame, end - time)
            time += step
            // First, because what sets out now has not moved yet.
            let ground = WrittenGround(controls: drawings.controls(on: drawings.boards))
            let home = ground.home(beside: time > length + 0.5 ? goal : drawings.pointer(), in: display.frame, clearOf: [])
            companion = companion.advanced(by: step, home: home, isMotionReduced: isMotionReduced)
            sway = sway.advanced(by: step, isOn: companion.isPerched && time < length && !isMotionReduced)
            // Claude writes a line in a tenth of a second.
            while arrived < lines.count, Double(arrived) * 0.1 <= time { arrive() }
            if time > length + 0.2, !drawings.isVoiceDone {
                drawings.isVoiceDone = true
                drawings.motion.voiceEnded()
            }
            drawings.tellNext()
            follow()
        }
    }

    private func follow() {
        let now = origin.addingTimeInterval(time)
        for screen in drawings.screens where screen.hasMarks {
            let sheet = MarksLayer(screen: screen).marks.sheet
            guard layers[screen.layer]?.sheet != sheet else { continue }
            layers[screen.layer] = (sheet, (layers[screen.layer]?.motion ?? InkMotion()).receiving(sheet.elements(.light), at: now))
        }
    }

    // MARK: Pictures

    /// The screen at this moment, or a part of it in points from the top left corner.
    func picture(of part: CGRect? = nil, scale: CGFloat = 1) throws -> CGImage {
        let part = part ?? CGRect(origin: .zero, size: size)
        let context = try XCTUnwrap(CGContext(
            data: nil, width: Int(part.width * scale), height: Int(part.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
            space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.interpolationQuality = .high
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -part.minX, y: part.maxY - size.height)
        context.draw(page, in: CGRect(origin: .zero, size: size))
        for board in drawings.boards { try draw(board, in: context, scale: scale) }
        context.saveGState()
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        drawNotes(in: context)
        for layer in layers.values { layer.motion.draw(in: context, at: origin.addingTimeInterval(time), isFade: isMotionReduced) }
        context.restoreGState()
        try drawCompanion(in: context, scale: scale)
        return try XCTUnwrap(context.makeImage())
    }

    /// They fade in once the companion is there, see `ScreenNotesView`.
    private func drawNotes(in context: CGContext) {
        for note in drawings.screens.flatMap(\.seenNotes) {
            let age = note.start.map { origin.addingTimeInterval(time).timeIntervalSince($0) } ?? 1
            context.saveGState()
            context.setAlpha(max(0, min(1, age / 0.18)))
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            note.sheet.draw(in: context)
            context.endTransparencyLayer()
            context.restoreGState()
        }
    }

    /// The finished picture, with its buttons.
    private func draw(_ board: OpenBoard, in context: CGContext, scale: CGFloat) throws {
        let card = BoardCard(
            laidOut: board.laidOut, paper: board.paper, isPinned: board.isPinned, hasLaTeX: board.board.latexKind != nil, progress: 1
        )
        let renderer = ImageRenderer(content: card.frame(width: board.frame.width, height: board.frame.height).environment(\.colorScheme, .light))
        renderer.scale = scale * 2
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -6), blur: 18, color: CGColor(gray: 0, alpha: 0.3))
        context.draw(try XCTUnwrap(renderer.cgImage), in: board.frame)
        context.restoreGState()
        drawStrip(of: board, in: context)
    }

    /// The line with the buttons under it, once the answer is over.
    private func drawStrip(of board: OpenBoard, in context: CGContext) {
        guard time > length, let scene = board.laidOut.scene, let player = drawings.motion.player(for: board.id) else { return }
        context.saveGState()
        context.translateBy(x: board.sheet.minX, y: board.sheet.maxY)
        context.scaleBy(x: 1, y: -1)
        StageStrip(on: scene.room.page, face: player.rest.face).marks(.light).forEach { $0.draw(in: context) }
        context.restoreGState()
    }

    private func drawCompanion(in context: CGContext, scale: CGFloat) throws {
        let model = CompanionModel()
        (model.isMotionReduced, model.isPointing, model.pose) = (true, companion.isAtWork, .init(rotation: companion.rotation + sway.turn))
        let hasEnded = arrived == lines.count && drawings.answer.queue.isEmpty && drawings.now() >= drawings.answer.queue.freeAt
        model.phase = task == nil ? time < length ? .speaking : .idle : hasEnded ? .idle : .thinking
        if let task, !companion.isDrawing, !hasEnded {
            let slip = WrittenVoice.Slip(text: task, isQuestion: true, isTask: true), home = CompanionMotion.home(beside: drawings.pointer(), in: display.frame)
            var ground = WrittenGround()
            drawings.ground(under: Just(slip)).sink { ground = $0.ground }.cancel()
            model.written = companion.look(of: slip, saying: nil, home: home, in: display.frame, on: ground, after: nil, pointer: drawings.pointer())
        }
        if case let .perched(perch) = companion.mode, let spot = perch.spot {
            model.spot = .init(offset: CGSize(width: spot.x - perch.center.x, height: perch.center.y - spot.y), tint: perch.tint)
            model.bubble = .init(text: perch.label, placement: perch.placement, tint: perch.tint)
        }
        let renderer = ImageRenderer(content: CompanionView(model: model))
        renderer.scale = scale * 2
        guard let image = renderer.cgImage else { return }
        let stage = CompanionMetrics.stageSize
        context.setAlpha(companion.opacity)
        context.draw(image, in: CGRect(
            x: companion.position.x - stage.width / 2, y: companion.position.y + sway.offset - stage.height / 2, width: stage.width, height: stage.height
        ))
        context.setAlpha(1)
    }

    /// Whether the companion has set out to the first thing.
    var hasBegun: Bool { companion.mode != .following }

    /// The middle of what is marked or pointed at now, or of the last board, in points from the top left corner: where to look.
    var center: CGPoint {
        if case let .perched(perch) = companion.mode, let spot = perch.spot { return CGPoint(x: spot.x, y: size.height - spot.y) }
        let seen = drawings.screens.flatMap { screen in screen.seen.sorted().compactMap { screen.area(of: screen.marks[$0]) } }
        let board = drawings.boards.last.map(\.sheet)
        let place = (seen.last ?? board).map { CGPoint(x: $0.midX, y: $0.midY) } ?? companion.position
        return CGPoint(x: place.x, y: size.height - place.y)
    }
}
