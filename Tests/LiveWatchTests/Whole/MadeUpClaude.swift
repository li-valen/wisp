import CoreGraphics
import Foundation
import LiveWatchCore
import LiveWatchFakes
import WispHandsCore
import XCTest

/// Stands in for Claude. It knows only what it was sent: it puts its pictures together to the screen it believes in, and reads
/// pixels off them.
final class MadeUpClaude: HandsBrain, @unchecked Sendable {
    typealias Script = @Sendable (Turn) async throws -> Void

    struct Turn: Sendable {
        let number: Int
        let message: String
        let pictures: [HandsPicture]
        let at: ContinuousClock.Instant
        let claude: MadeUpClaude
        fileprivate let piece: @Sendable (String) -> Void

        /// Arrives in small pieces, cut anywhere.
        func write(_ text: String) {
            let letters = Array(text)
            for start in stride(from: 0, to: letters.count, by: 7) {
                piece(String(letters[start..<min(start + 7, letters.count)]))
            }
        }

        /// Time in which Claude thinks or writes something else.
        func pause(_ time: Duration) async throws { try await claude.clock.sleep(until: claude.clock.now + time) }

        /// The number of an element in the list, such as `button "Save"`. "e0", which there never is, when it is not in it.
        func id(of element: String) -> String {
            let line = message.split(separator: "\n").first { $0.hasPrefix("e") && $0.contains(" \(element)") }
            return line.flatMap { $0.split(separator: " ").first }.map(String.init) ?? "e0"
        }

        /// As Claude names the middle of that place, in the newest picture that shows it: "120 80", or "40 20 s3" in a part.
        func pixel(of place: CGRect) throws -> String { try claude.pixel(at: CGPoint(x: place.midX, y: place.midY)) }
    }

    fileprivate let clock: VirtualClock
    private let lock = NSLock()
    private var asked: [Turn] = []
    /// Every picture so far, the newest last.
    private var known: [HandsPicture] = []
    private let onTurn: @Sendable (Turn) throws -> Void
    private let script: Script
    /// How long the live view is on before the script begins. Nil if the script brings the first step itself.
    @MainActor var warmUp: Duration?
    /// Whether it is on. On a busy Mac the made-up time can run ahead of the work that this takes.
    @MainActor var isLive: () -> Bool = { true }

    /// `onTurn` is called before the script, to compare what Claude believes with what is there.
    init(clock: VirtualClock, onTurn: @escaping @Sendable (Turn) throws -> Void = { _ in }, script: @escaping Script) {
        self.clock = clock
        self.onTurn = onTurn
        self.script = script
    }

    var turns: [Turn] { lock.withLock { asked } }

    func reply(to turn: HandsTurn) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let turn = Turn(
                number: turn.number, message: HandsPrompt.message(for: turn), pictures: turn.look.pictures, at: clock.now,
                claude: self
            ) { continuation.yield($0) }
            lock.withLock {
                asked.append(turn)
                known += turn.pictures
            }
            let writing = Task { [self, script, onTurn] in
                do {
                    try onTurn(turn)
                    try await begin(turn)
                    try await script(turn)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in writing.cancel() }
        }
    }

    /// The live view only begins with a step. This one does nothing.
    private func begin(_ turn: Turn) async throws {
        guard turn.number == 1, let warmUp = await warmUp else { return }
        turn.write("@do key cmd+c\n")
        try await turn.pause(warmUp)
        for _ in 0..<50 where await !isLive() { try await turn.pause(.milliseconds(100)) }
    }

    private func pixel(at point: CGPoint) throws -> String {
        let picture = try XCTUnwrap(lock.withLock { known.last { $0.screen.pixel(of: point) != nil } }, "Claude never saw it")
        let pixel = try XCTUnwrap(picture.screen.pixel(of: point))
        return "\(Int(pixel.x)) \(Int(pixel.y))" + (pixel.screen == 1 ? "" : " s\(pixel.screen)")
    }

    /// How that display looks to Claude: its pictures laid on top of each other, each where it says it belongs.
    func belief(about display: LiveDisplay) throws -> GrayImage {
        let blank = [UInt8](repeating: 0, count: display.pixelWidth * display.pixelHeight)
        var belief = try XCTUnwrap(GrayImage(width: display.pixelWidth, height: display.pixelHeight, bytes: blank))
        for picture in lock.withLock({ known }) {
            let middle = CGPoint(x: picture.screen.frame.midX, y: picture.screen.frame.midY)
            guard display.frame.contains(middle) else { continue }
            let gray = try MadeUpMacPicture.gray(ofJPEG: picture.jpeg)
            XCTAssertEqual(gray.width, picture.screen.pixelWidth, "Claude was told another size")
            XCTAssertEqual(gray.height, picture.screen.pixelHeight, "Claude was told another size")
            let area = try XCTUnwrap(display.pixels(of: picture.screen.frame))
            var bytes = belief.bytes
            for row in 0..<min(area.height, gray.height) {
                let start = (area.y + row) * belief.width + area.x
                let line = (row * gray.width)..<((row + 1) * gray.width)
                bytes.replaceSubrange(start..<(start + gray.width), with: gray.bytes[line])
            }
            belief = try XCTUnwrap(GrayImage(width: belief.width, height: belief.height, bytes: bytes))
        }
        return belief
    }
}
