import SwiftUI
import WispCore
import XCTest
@testable import Wisp

/// No answer may be heard later because its words are shown, and the slip comes and goes without moving anything.
@MainActor
final class CaptionSpeedTests: XCTestCase {
    /// Until the first sound, a sentence is only kept. Nobody asks for a setting, looks at a drawing or lays out a line.
    func testNothingIsDoneBeforeTheFirstSound() async throws {
        let rig = try await VoiceRig.ready()
        defer { rig.remove() }
        rig.voice.take(.milliseconds(3))
        let speaker = Speaker(natural: rig.natural) { SilentSynthesizer() }
        var asked = 0, slipsAtFirstSound = -1
        speaker.captions.isWanted = { asked += 1; return true }
        speaker.captions.isShowing = { asked += 1; return false }
        speaker.captions.nextLine = { asked += 1; return .words }
        speaker.onFirstSound = { slipsAtFirstSound = speaker.paper.slip == nil ? asked : -2 }
        speaker.expectAnswer(to: "Where is it?")
        speaker.answerBegins()
        speaker.enqueue("It is up here, in the second group from the left.")
        XCTAssertEqual(asked, 0)
        try await until("it is heard") { slipsAtFirstSound != -1 }
        XCTAssertEqual(slipsAtFirstSound, 0, "The slip comes after the sound and never before it")
        XCTAssertNotNil(speaker.paper.slip)
        speaker.stop()
    }

    func testKeepingASentenceTakesNoTime() {
        let captions = Captions(on: WrittenVoice()), sentence = SlipTextTests.long
        captions.add(sentence)
        let time = ContinuousClock().measure { for _ in 0 ..< 1000 { captions.add(sentence) } }
        XCTAssertLessThan(time / 1000, .microseconds(200))
        print("Kept a sentence in \(time / 1000)")
    }

    // MARK: Coming and going

    /// The part of the stage that has anything on it right of the ember.
    private func painted(in host: NSView) throws -> CGRect {
        host.layoutSubtreeIfNeeded()
        let picture = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: picture)
        let scale = CGFloat(picture.pixelsWide) / host.bounds.width
        var box = CGRect.null
        for y in 0 ..< picture.pixelsHigh {
            for x in Int((host.bounds.midX + CompanionMetrics.bubbleGap - 3) * scale) ..< picture.pixelsWide where (picture.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.02 {
                box = box.union(CGRect(x: x, y: y, width: 1, height: 1))
            }
        }
        return box
    }

    /// The window is never shown.
    func testItFadesWhereItStands() async throws {
        let model = CompanionModel(), text = try XCTUnwrap(SlipText.captions(of: "It is up here, in the second group from the left.", breath: 80).first)
        let place = WrittenPlace(following: CGPoint(x: 700, y: 500), saying: nil, pointer: CGPoint(x: 674, y: 526), in: TwoDisplays.laptop.frame)
        (model.isMotionReduced, model.written) = (true, .init(slip: .init(text: text, isCaption: true), spot: place.spot(for: text.size)))
        let host = NSHostingView(rootView: CompanionView(model: model))
        host.sizingOptions = []
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: CompanionMetrics.stageSize), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(300))
        let before = try painted(in: host)
        XCTAssertFalse(before.isNull)
        model.written = nil
        for _ in 0 ..< 12 {
            let box = try painted(in: host)
            XCTAssertTrue(box.isNull || before.insetBy(dx: -2, dy: -2).contains(box), "\(box) instead of \(before)")
            try await Task.sleep(for: .milliseconds(15))
        }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(try painted(in: host).isNull)
    }

    // MARK: Two displays

    /// The ember goes along to the display with the pointer, and the slip with it.
    func testOnEveryDisplayItIsWholeAndNearTheEmber() throws {
        let slips = [SlipText.captions(of: "Lima.", breath: 80), SlipText.captions(of: SlipTextTests.long + ".", breath: 80)].flatMap { $0 }
        for display in TwoDisplays.all.map(\.frame) {
            for x in [display.minX + 1, display.midX, display.maxX - 1] {
                for y in [display.minY + 1, display.midY, display.maxY - 1] {
                    let pointer = CGPoint(x: x, y: y), home = CompanionMotion.home(beside: pointer, in: display)
                    for text in slips {
                        let look = CompanionMotion.resting(at: home).look(
                            of: .init(text: text, isCaption: true), saying: nil, home: home, in: display, on: WrittenGround(), after: nil, pointer: pointer
                        )
                        let middle = CGPoint(x: home.x + look.spot.offset.width, y: home.y - look.spot.offset.height), size = text.size
                        let frame = CGRect(x: middle.x - size.width / 2, y: middle.y - size.height / 2, width: size.width, height: size.height)
                        XCTAssertTrue(display.contains(frame), "\(pointer): \(frame)")
                        XCTAssertLessThan(hypot(max(frame.minX - home.x, home.x - frame.maxX, 0), max(frame.minY - home.y, home.y - frame.maxY, 0)), 45)
                        XCTAssertFalse(frame.contains(pointer))
                    }
                }
            }
        }
    }
}
