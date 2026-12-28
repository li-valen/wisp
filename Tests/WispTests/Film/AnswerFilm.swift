import SwiftUI
import WispCore
import XCTest
@testable import Wisp
@testable import WispCanvas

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
    private let origin = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private(set) var time = 0.0
    private var arrived = 0
    private var companion: CompanionMotion
    private var sway = EmberSway()
    private var layers: [UUID: (sheet: MarkSheet, motion: InkMotion)] = [:]
    private let isMotionReduced: Bool
    /// How long the voice of the whole answer takes.
    var length: Double { sentences.last?.end ?? 0 }

    /// - Parameters:
    ///   - answer: Draw lines and sentences, as Claude writes them. A sentence can begin with the second at which it is said, as in "[2.5] Here".
    ///   - width: How wide the screen is in points.
    ///   - sent: How wide the picture was that Claude saw. The places in the answer are its pixels. Nil if it was `page`.
    init(_ answer: String, over page: CGImage, width: CGFloat? = nil, sent: CGFloat? = nil, pointer: CGPoint = CGPoint(x: 260, y: 560), isMotionReduced: Bool = false) throws {
        self.page = page
        let pixels = sent ?? CGFloat(page.width)
        self.sent = PixelSize(width: Int(pixels), height: Int((pixels * CGFloat(page.height) / CGFloat(page.width)).rounded()))
        self.isMotionReduced = isMotionReduced
        size = CGSize(width: width ?? CGFloat(page.width), height: ((width ?? CGFloat(page.width)) * CGFloat(page.height) / CGFloat(page.width)).rounded())
        display = Display(frame: CGRect(origin: .zero, size: size), visibleFrame: CGRect(origin: .zero, size: size))
        (lines, sentences) = Self.read(answer)
        let (display, home) = (display, CGPoint(x: pointer.x, y: size.height - pointer.y))
        drawings = Drawings(displays: { [display] }, pointer: { home }, reader: { ScreenReader.words(on: $0) })
        companion = .resting(at: CompanionMotion.home(beside: home, in: display.frame))
        drawings.now = { [unowned self] in origin.addingTimeInterval(time) }
        drawings.voice = { [unowned self] in place }
        let picture = ScreenImage(jpeg: try XCTUnwrap(NSBitmapImageRep(cgImage: page).representation(using: .jpeg, properties: [.compressionFactor: 0.9])), label: "Screen", size: self.sent)
        _ = drawings.begin(question: "What is this?", on: [CapturedScreen(image: picture, displayFrame: display.frame, hasCursor: true)], isDrawing: true)
        drawings.onDraw = { [unowned self] job in
            let next = companion.departing(toDraw: job, isMotionReduced: isMotionReduced)
            companion = next.motion
            return next.wait
        }
        drawings.onHurry = { [unowned self] in companion = companion.hurrying(within: $0) }
        drawings.onPoint = { [unowned self] in point(at: $0) }
    }

    /// As in the app, the picture is looked at while Claude begins to write. Wait for it before the film runs.
    func getReady() async throws {
        while !drawings.answer.reading.unseen.isEmpty || !drawings.answer.reading.unread.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
    }

    private func point(at target: PointTarget) {
        let place = CGPoint(x: target.x * size.width / CGFloat(sent.width), y: size.height - target.y * size.height / CGFloat(sent.height))
        var perch = Perch(target: place, label: target.label, screen: display.frame)
        (perch.spot, perch.tint) = (place, drawings.tint(at: place))
        companion = companion.departing(for: perch, within: Drawings.pointTime)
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
            let home = CompanionMotion.home(beside: drawings.pointer(), in: display.frame)
            companion = companion.advanced(by: step, home: home, isMotionReduced: isMotionReduced)
            sway = sway.advanced(by: step, isOn: companion.isPerched && time < length && !isMotionReduced)
            // Claude writes a line in a tenth of a second.
            while arrived < lines.count, Double(arrived) * 0.1 <= time {
                _ = drawings.words(in: lines[arrived] + "\n")
                arrived += 1
                if arrived == lines.count { _ = drawings.finish() }
            }
            if time > length + 0.2 { drawings.isVoiceDone = true }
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
        context.saveGState()
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        for layer in layers.values { layer.motion.draw(in: context, at: origin.addingTimeInterval(time), isFade: isMotionReduced) }
        context.restoreGState()
        try drawCompanion(in: context, scale: scale)
        return try XCTUnwrap(context.makeImage())
    }

    private func drawCompanion(in context: CGContext, scale: CGFloat) throws {
        let model = CompanionModel()
        (model.isMotionReduced, model.isPointing, model.pose) = (true, companion.isAtWork, .init(rotation: companion.rotation + sway.turn))
        model.phase = time < length ? .speaking : .idle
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

    /// The middle of what is marked or pointed at now, in points from the top left corner: where to look.
    var center: CGPoint {
        if case let .perched(perch) = companion.mode, let spot = perch.spot { return CGPoint(x: spot.x, y: size.height - spot.y) }
        let seen = drawings.screens.flatMap { screen in screen.seen.sorted().compactMap { screen.area(of: screen.marks[$0]) } }
        let place = seen.last.map { CGPoint(x: $0.midX, y: $0.midY) } ?? companion.position
        return CGPoint(x: place.x, y: size.height - place.y)
    }
}
