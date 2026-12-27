import Foundation
import os

/// The sentences that are about to be heard, one after the other without a gap or a click.
///
/// The audio thread reads from it while the main thread adds to it. Reading never allocates or frees memory. The place
/// is kept here and not in the audio engine, so speech goes on where it was when the output device changes.
final class SpeechTape: @unchecked Sendable {
    struct Piece: Sendable {
        let id: Int
        let samples: [Float]
    }

    private struct State {
        var pieces: [Piece] = []
        /// How many pieces at the front were played and only wait to be taken away by the main thread.
        var done = 0
        /// The next sample of the piece at `done`.
        var offset = 0
        var isPaused = false
        /// What is left of the sound that was cut off, faded out, and how much of it was played.
        var tail: [Float] = []
        var tailOffset = 0
        /// Samples since speech went on after a pause, for a fade in.
        var sinceResume = Int.max
    }

    private let fade: Int
    private let state = OSAllocatedUnfairLock(initialState: State())

    /// `fade` is how many samples a cut takes, so that it does not click.
    init(fade: Int) { self.fade = fade }

    func append(_ piece: Piece) {
        state.withLock { $0.pieces += [piece] }
    }

    /// Falls silent within `fade` samples and keeps the place.
    func pause() {
        cutOff { $0.isPaused = true }
    }

    func resume() {
        state.withLock { state in
            guard state.isPaused else { return }
            state.isPaused = false
            state.sinceResume = 0
        }
    }

    /// Falls silent within `fade` samples and forgets everything.
    func clear() {
        cutOff { state in
            (state.pieces, state.done, state.offset) = ([], 0, 0)
            (state.isPaused, state.sinceResume) = (false, .max)
        }
    }

    /// The pieces that were played since the last call.
    func takeDone() -> [Int] {
        // The samples are freed after the lock is open again.
        let done = state.withLock { state -> [Piece] in
            let done = Array(state.pieces[..<state.done])
            state.pieces.removeFirst(state.done)
            state.done = 0
            return done
        }
        return done.map(\.id)
    }

    /// Fills `output`. Returns whether a piece ended.
    func read(into output: UnsafeMutableBufferPointer<Float>) -> Bool {
        state.withLockUnchecked { state in
            var written = readTail(&state, into: output)
            let before = state.done
            while written < output.count, !state.isPaused, state.done < state.pieces.count {
                written += readPiece(&state, into: UnsafeMutableBufferPointer(rebasing: output[written...]))
            }
            if written < output.count { UnsafeMutableBufferPointer(rebasing: output[written...]).update(repeating: 0) }
            return state.done > before
        }
    }

    private func readTail(_ state: inout State, into output: UnsafeMutableBufferPointer<Float>) -> Int {
        let count = min(state.tail.count - state.tailOffset, output.count)
        guard count > 0 else { return 0 }
        for index in 0..<count { output[index] = state.tail[state.tailOffset + index] }
        state.tailOffset += count
        return count
    }

    private func readPiece(_ state: inout State, into output: UnsafeMutableBufferPointer<Float>) -> Int {
        let total = state.pieces[state.done].samples.count
        let count = min(total - state.offset, output.count)
        for index in 0..<count {
            var sample = state.pieces[state.done].samples[state.offset + index]
            if state.sinceResume < fade {
                sample *= Float(state.sinceResume) / Float(fade)
                state.sinceResume += 1
            }
            output[index] = sample
        }
        state.offset += count
        if state.offset == total { (state.done, state.offset) = (state.done + 1, 0) }
        return count
    }

    /// Lets what comes next fade out, and changes the rest at once.
    private func cutOff(_ change: @Sendable (inout State) -> Void) {
        state.withLock { state in
            if !state.isPaused, state.done < state.pieces.count {
                let rest = state.pieces[state.done].samples[state.offset...].prefix(fade)
                let isHeard = state.offset > 0 || state.done > 0
                state.tail = isHeard ? rest.enumerated().map { $1 * (1 - Float($0 + 1) / Float(fade)) } : []
                state.tailOffset = 0
            }
            change(&state)
        }
    }
}
