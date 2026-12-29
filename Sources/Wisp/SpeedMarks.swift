import os

/// The moments between letting go of the keys and seeing and hearing the answer.
///
/// Each one is also a signpost, so Instruments or `log stream --signpost` can time a real question. A signpost says only
/// that the moment came, never what was asked or answered.
enum Milestone: Hashable {
    case released, transcript, pictures, asked, firstText, firstInk, firstSpeech, firstSound

    private static let signposter = OSSignposter(subsystem: "com.valen.wisp", category: "speed")

    func signpost() {
        Self.signposter.emitEvent(name)
    }

    private var name: StaticString {
        switch self {
        case .released: "keys released"
        case .transcript: "transcript ready"
        case .pictures: "pictures encoded"
        case .asked: "question handed over"
        case .firstText: "first text"
        case .firstInk: "first mark or board"
        case .firstSpeech: "first words handed to the voice"
        case .firstSound: "first sound"
        }
    }
}
