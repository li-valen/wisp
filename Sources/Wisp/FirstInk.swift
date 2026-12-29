import Foundation

/// How long it takes until an answer can be seen: a mark, the ember beside a thing, or a board.
extension AppState {
    /// Something of the answer is there in so many seconds. The way there is no ink yet: when the answer is stopped on it, nobody has seen anything.
    func inkComes(in seconds: TimeInterval) {
        // A step that a guide tells, or an answer that comes once more, is no part of what was counted last.
        guard !drawings.told.isStep, !drawings.answer.isAgain, record.times?.reached[.firstInk] == nil else { return }
        inkTask?.cancel()
        guard seconds > 0 else { return mark(.firstInk) }
        inkTask = Task { [weak self] in
            // Sleeping only fails when it was cancelled, and it can end normally although the cancellation came first.
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            guard let self, !Task.isCancelled, record.times?.reached[.firstInk] == nil else { return }
            mark(.firstInk)
        }
    }
}

extension StepTimes {
    /// "Something to see after 2.1 s, to hear after 2.4 s." Nil if neither came.
    func words(in locale: Locale = .current) -> String? {
        func seconds(_ milestone: Milestone) -> String? {
            reached[milestone].map { ($0 / .seconds(1)).formatted(.number.precision(.fractionLength(1)).locale(locale)) + " s" }
        }
        return switch (seconds(.firstInk), seconds(.firstSound)) {
        case let (ink?, sound?): "Something to see after \(ink), to hear after \(sound)."
        case let (ink?, nil): "Something to see after \(ink)."
        case let (nil, sound?): "Something to hear after \(sound)."
        case (nil, nil): nil
        }
    }
}
