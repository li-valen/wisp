import SwiftUI
import XCTest
@testable import Wisp

/// Renders answers over pictures of pages, to look at. No window is opened, nothing is said, and no screen is looked at.
///
///     WISP_STRIPS=<folder> WISP_ANSWERS=<folder> swift test --filter AnswerStrips
///
/// The second folder holds one text for each answer: "page: article.png" (a picture beside it, or a whole path), "width: 1600" (the screen in
/// points, if the picture has more pixels), "sent: 1600" (how wide the picture was that Claude saw, if another one), "then: 260 560" (where the pointer goes at the end) and then the draw lines and sentences as Claude writes them. A sentence can begin with the second
/// at which it is said, as in "[2.5] Here it is." Each answer gives three pictures: `<name>-start.png`, its first two seconds in steps of 0.15,
/// close up, `<name>-sentences.png`, the whole screen near the end of each sentence and once the voice is done, and `<name>-close.png`, the
/// same sentences close up. With "guest: Show them the button" Claude Code has asked that, so nothing is said: then there is only `<name>-guest.png`, the
/// whole screen twice a second.
/// `WISP_CALM=1` shows it as with reduced motion.
@MainActor
final class AnswerStrips: XCTestCase {
    private struct Script {
        let name: String
        let page: URL
        let width: CGFloat?
        let sent: CGFloat?
        let later: CGPoint?
        let guest: String?
        let answer: String

        init(_ file: URL) throws {
            let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
            func value(_ key: String) -> String? { lines.first { $0.hasPrefix(key + ":") }.map { $0.dropFirst(key.count + 1).trimmingCharacters(in: .whitespaces) } }
            let page = try XCTUnwrap(value("page"), "\(file.lastPathComponent) names no page")
            name = file.deletingPathExtension().lastPathComponent
            self.page = page.hasPrefix("/") ? URL(filePath: page) : file.deletingLastPathComponent().appending(path: page)
            width = value("width").flatMap(Double.init).map { CGFloat($0) }
            sent = value("sent").flatMap(Double.init).map { CGFloat($0) }
            let place = value("then")?.split(separator: " ").compactMap { Double($0) } ?? []
            guest = value("guest")
            later = place.count == 2 ? CGPoint(x: place[0], y: place[1]) : nil
            answer = lines.filter { line in !["page:", "width:", "sent:", "then:", "guest:"].contains { line.hasPrefix($0) } }.joined(separator: "\n")
        }
    }

    private typealias Moment = (picture: CGImage, caption: String)
    private static let step = 0.15, close = CGSize(width: 640, height: 400)

    func testRenderEveryAnswer() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let target = environment["WISP_STRIPS"], let source = environment["WISP_ANSWERS"] else { throw XCTSkip("Set WISP_STRIPS and WISP_ANSWERS to folders") }
        let folder = URL(filePath: target), isCalm = environment["WISP_CALM"] != nil
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let files = try FileManager.default.contentsOfDirectory(at: URL(filePath: source), includingPropertiesForKeys: nil).filter { $0.pathExtension == "txt" }
        for file in files.sorted(by: { $0.path < $1.path }) {
            let script = try Script(file)
            let page = try XCTUnwrap(NSImage(contentsOf: script.page)?.cgImage(forProposedRect: nil, context: nil, hints: nil), script.page.path)
            func film() async throws -> AnswerFilm {
                let film = try AnswerFilm(script.answer, over: page, width: script.width, sent: script.sent, then: script.later, isMotionReduced: isCalm, for: script.guest)
                try await film.getReady()
                return film
            }
            guard script.guest == nil else {
                try save(twiceASecond(of: try await film()), columns: 3, folder.appending(path: "\(script.name)-guest.png"))
                continue
            }
            try save(start(of: try await film(), named: try await film()), columns: 4, folder.appending(path: "\(script.name)-start.png"))
            try save(sentences(of: try await film()), columns: 2, folder.appending(path: "\(script.name)-sentences.png"))
            try save(closeUps(of: try await film()), columns: 2, folder.appending(path: "\(script.name)-close.png"))
        }
    }

    /// From the beginning of the first sentence that has a mark. Another film of the same answer tells where that is.
    private func start(of film: AnswerFilm, named scout: AnswerFilm) throws -> [Moment] {
        scout.run(to: 0.4)
        while !scout.hasBegun, scout.time < scout.length { scout.run(to: scout.time + 0.05) }
        let first = max(0, scout.time - 0.1)
        scout.run(to: first + 0.6)
        let part = part(of: film.size, around: scout.center)
        return try (0 ..< 16).map { index in
            film.run(to: first + Double(index) * Self.step)
            return (try film.picture(of: part, scale: 1.25), String(format: "%.2f s", film.time))
        }
    }

    private func twiceASecond(of film: AnswerFilm) throws -> [Moment] {
        try (1 ... 15).map { index in
            film.run(to: Double(index) * 0.5)
            return (try film.picture(scale: 0.6), String(format: "%.1f s", film.time))
        }
    }

    private func part(of size: CGSize, around center: CGPoint) -> CGRect {
        let (width, height) = (min(Self.close.width, size.width), min(Self.close.height, size.height))
        return CGRect(x: max(0, min(center.x - width / 2, size.width - width)), y: max(0, min(center.y - height / 2, size.height - height)), width: width, height: height)
    }

    private func closeUps(of film: AnswerFilm) throws -> [Moment] {
        try film.sentences.map { sentence in
            film.run(to: max(sentence.end - 0.05, film.time))
            return (try film.picture(of: part(of: film.size, around: film.center), scale: 2), String(format: "%.1f s  ", film.time) + sentence.words)
        }
    }

    private func sentences(of film: AnswerFilm) throws -> [Moment] {
        let said = try film.sentences.map { sentence -> Moment in
            film.run(to: max(sentence.end - 0.05, film.time))
            return (try film.picture(), String(format: "%.1f s  ", film.time) + sentence.words)
        }
        film.run(to: film.length + 2)
        return said + [(try film.picture(), "two seconds after the voice")]
    }

    private func save(_ moments: [Moment], columns: Int, _ file: URL) throws {
        let rows = stride(from: 0, to: moments.count, by: columns).map { Array(moments[$0 ..< min($0 + columns, moments.count)]) }
        let sheet = VStack(alignment: .leading, spacing: 10) {
            ForEach(rows.indices, id: \.self) { row in
                HStack(alignment: .top, spacing: 10) {
                    ForEach(rows[row].indices, id: \.self) { index in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(rows[row][index].caption).font(.system(size: columns > 2 ? 15 : 24, weight: .medium)).foregroundStyle(.black)
                            Image(decorative: rows[row][index].picture, scale: 1)
                        }
                    }
                }
            }
        }
        let renderer = ImageRenderer(content: sheet.padding(12).background(Color(white: 0.85)))
        let png = try XCTUnwrap(NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage)).representation(using: .png, properties: [:]))
        try png.write(to: file)
    }
}
