/// Two models read the same sound, and whoever is surer of it is believed. The first one knows 25 languages, is better at sentences whose beginning is missing and among other
/// voices, and writes German or Portuguese now and then where English was mumbled. The second one has only ever learned English and is better at names. In `EarsBench errors`
/// they get fewer words wrong together than the first one did with a list of expected words, in each of six conditions, and take no longer: that list needs a reading of its own.
public final class SecondReader: SpeechReading {
    private let first: any SpeechReading, second: any SpeechReading
    /// From here on the first one is believed without asking the other. That spares most questions the second reading, and costs nothing.
    private let sure: Double

    public init(_ first: any SpeechReading, and second: any SpeechReading, sure: Double = SecondReader.standard) { (self.first, self.second, self.sure) = (first, second, sure) }

    public static let standard = 0.97

    public func read(_ sound: [Float], in language: String?, expecting words: [String]) async throws -> ReadSpeech {
        let one = try await first.read(sound, in: language, expecting: words)
        guard language == "en", let certainty = one.certainty, certainty < sure else { return one }
        do {
            let other = try await second.read(sound, in: language, expecting: [])
            return other.certainty ?? 0 > certainty ? other : one
        } catch is CancellationError { throw CancellationError() } catch { return one }  // then the first one is all there is, as before
    }

    public func forget() async {
        await first.forget()
        await second.forget()
    }
}
