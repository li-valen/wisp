import XCTest
@testable import WispHandsCore

final class VolumeWordsTests: XCTestCase {
    func testWhatIsSaidAboutTheVolume() {
        let up = VolumeWish.by(VolumeWish.step), down = VolumeWish.by(-VolumeWish.step), bit = VolumeWish.by(VolumeWish.step / 2)
        for (sentence, wish) in [
            ("Mute", .mute), ("mute the sound", .mute), ("Mute my Mac, please.", .mute), ("turn off the sound", .mute), ("turn the sound off", .mute), ("sound off", .mute), ("Unmute", .unmute), ("turn the sound back on", .unmute),
            ("volume up", up), ("Turn the volume up", up), ("turn up the volume", up), ("turn it up", up), ("louder", up), ("Make it louder", up), ("make it softer", down), ("make the sound a bit softer", .by(-VolumeWish.step / 2)), ("raise the volume", up), ("volume down", down), ("turn it down", down), ("quieter", down),
            ("lower the volume", down), ("a bit louder", bit), ("a little louder please", bit), ("volume up a bit", bit), ("turn it up a little", bit), ("a lot louder", .by(VolumeWish.step * 2)), ("volume up by 10", .by(10)),
            ("volume down by 5 percent", .by(-5)), ("volume 40", .to(40)), ("Volume 40%", .to(40)), ("set the volume to 40 percent", .to(40)), ("volume at forty five", .to(45)), ("volume to twenty", .to(20)), ("turn the volume down to 15", .to(15)),
            ("volume zero", .to(0)), ("40 percent volume", .to(40)), ("full volume", .to(100)), ("volume to the max", .to(100)), ("turn it all the way up", .to(100)), ("half volume", .to(50)), ("Can you turn the volume down a bit?", .by(-VolumeWish.step / 2)),
        ] as [(String, VolumeWish)] {
            XCTAssertEqual(VolumeWords.wish(in: sentence), wish, sentence)
        }
    }

    func testEverythingElseIsForClaude() {
        for sentence in [
            "mute it", "mute this tab", "mute Anna", "volume", "volume 140", "what is the volume", "the volume of a sphere", "volume of this cone", "turn it", "turn it off", "turn on dark mode", "louder than what", "how do I mute this",
            "volume 40 for this video", "turn it upside down", "up", "down", "40 percent", "quiet", "sound", "turn up at five", "stop the music", "volume?",
            "softer", "a bit softer", "a little softer", "much softer",
        ] {
            XCTAssertNil(VolumeWords.wish(in: sentence), sentence)
        }
    }

    func testEveryBeginningIsNoticed() {
        for sentence in ["turn the volume up a little bit please", "set the volume to forty five percent", "Can you turn the sound back on", "volume down by ten percent", "make it a bit louder", "mute the sound for now", "forty percent volume"] {
            XCTAssertNotNil(VolumeWords.wish(in: sentence), sentence)
            let words = sentence.split(separator: " ")
            for count in 0 ... words.count {
                let soFar = words.prefix(count).joined(separator: " ")
                XCTAssertTrue(VolumeWords.mayBecomeWish(soFar), "“\(soFar)” of “\(sentence)”")
            }
        }
        for sentence in ["The volume of a sphere", "Turn on dark mode", "Mute this tab", "Set the title to", "Make it blue", "What does this do", "volume of this cone"] { XCTAssertFalse(VolumeWords.mayBecomeWish(sentence), sentence) }
    }

    // MARK: - What it makes of the sound

    private func level(_ volume: Double?, _ isMuted: Bool? = false) -> SoundLevel { SoundLevel(volume: volume, isMuted: isMuted) }

    func testTheVolumeStaysWithinItsLimits() {
        XCTAssertEqual(VolumeWish.by(12).applied(to: level(0.5)), level(0.62))
        XCTAssertEqual(VolumeWish.by(12).applied(to: level(0.95)), level(1))
        XCTAssertEqual(VolumeWish.by(-12).applied(to: level(0.05)), level(0))
        XCTAssertEqual(VolumeWish.to(40).applied(to: level(0.9)), level(0.4))
    }

    /// Whoever wants it louder wants to hear something.
    func testLouderAlsoTurnsTheSoundOn() {
        XCTAssertEqual(VolumeWish.by(12).applied(to: level(0.5, true)), level(0.62, false))
        XCTAssertEqual(VolumeWish.to(40).applied(to: level(0.5, true)), level(0.4, false))
        XCTAssertEqual(VolumeWish.by(-12).applied(to: level(0.5, true)), level(0.38, true))
        XCTAssertEqual(VolumeWish.to(0).applied(to: level(0.5, true)), level(0, true))
        XCTAssertEqual(VolumeWish.unmute.applied(to: level(0.5, true)), level(0.5, false))
        XCTAssertEqual(VolumeWish.unmute.applied(to: level(0, true)), level(SoundLevel.audible, false), "at 0 nothing would be heard")
    }

    /// Many displays and some interfaces lack one or both.
    func testADeviceThatLacksAMuteSwitchOrAVolume() {
        XCTAssertEqual(VolumeWish.mute.applied(to: level(0.5, nil)), level(0, nil))
        XCTAssertEqual(VolumeWish.unmute.applied(to: level(0, nil), before: 0.7), level(0.7, nil))
        XCTAssertEqual(VolumeWish.mute.applied(to: level(nil)), level(nil, true))
        XCTAssertEqual(VolumeWish.to(0).applied(to: level(nil)), level(nil, true))
        for wish in [VolumeWish.by(12), .to(40)] { XCTAssertNil(wish.applied(to: level(nil))) }
        for wish in [VolumeWish.mute, .unmute, .by(12), .to(40)] { XCTAssertNil(wish.applied(to: level(nil, nil))) }
    }

    func testWhatIsShownAboutIt() {
        XCTAssertEqual([level(0.4), level(0.404), level(0), level(0.4, true), level(1), level(nil, true), level(nil, false)].map(\.words), ["Volume 40%", "Volume 40%", "Volume 0%", "Muted", "Volume 100%", "Muted", "Sound on"])
    }
}
