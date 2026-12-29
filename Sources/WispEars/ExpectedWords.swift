extension SpeechReading {
    /// Reads with the expected words, but only if there is something to be heard without them. They push the model so hard that it finds some in a hum or in
    /// a quiet room: in 4 of 40 sounds without a voice, and in none without them (`EarsBench nothing`).
    /// - Parameter hasHeard: Whether something was heard in an earlier part of the same sound. Then one reading is enough.
    public func speech(of sound: [Float], in language: String?, expecting words: [String], hasHeard: Bool) async throws -> ReadSpeech {
        if !hasHeard {
            let plain = try await read(sound, in: language, expecting: [])
            if plain.text.isEmpty || words.isEmpty { return plain }
        }
        return try await read(sound, in: language, expecting: words)
    }

    public func text(of sound: [Float], in language: String?, expecting words: [String], hasHeard: Bool) async throws -> String {
        try await speech(of: sound, in: language, expecting: words, hasHeard: hasHeard).text
    }
}
