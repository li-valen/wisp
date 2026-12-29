import AVFoundation
import os

/// The sound of one hold, in memory only. The microphone adds to it on its own thread, and whoever reads takes a copy.
public final class SoundSoFar: Sendable {
    private struct State {
        var samples: [Float] = []
        var isOver = false
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    public init() {}

    /// Takes the first channel of a buffer in the format of `Parakeet`.
    public func append(_ buffer: AVAudioPCMBuffer) {
        guard let channel = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
        append(Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))))
    }

    /// What comes after `forget()` is not kept.
    public func append(_ samples: [Float]) {
        state.withLock { if !$0.isOver { $0.samples += samples } }
    }

    public var samples: [Float] { state.withLock { $0.samples } }
    public var count: Int { state.withLock { $0.samples.count } }

    /// Nothing of it is left after this.
    public func forget() {
        state.withLock { $0 = State(samples: [], isOver: true) }
    }
}
