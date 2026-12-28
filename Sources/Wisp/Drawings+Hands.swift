import WispCanvas

/// What drawing has to know about an answer that also does things on the Mac. It can have several replies, because Claude looks at the
/// screen again in between. All of them draw on the same boards.
extension Drawings {
    /// One reply is complete, and another may follow. Returns the words that were held back at its end.
    func endReply() -> String {
        let rest = spoken(answer.splitter.lastLines())
        wordsEnded()
        replyEnds()
        return rest
    }

    /// The next reply is about these pictures, so its marks count in their pixels. One that was not taken anew is empty.
    func lookAnew(at pictures: [CapturedScreen]) {
        lookAway()
        forgetTheRest()
        removeMarks()
        screens = Self.screens(for: pictures)
        (answer.pictures, answer.isBlind) = (pictures, false)
        keeper.begins(with: pictures)
        readPictures()
    }

    /// Which window a step changes.
    enum ChangedWindow: Equatable {
        case front
        case numbered(UInt32)
        /// It only brings another one up, or it happens where nothing is marked.
        case none
    }

    /// A step is about to change what is on the screens. What was marked before would sit on the wrong thing, so it goes, and nothing is
    /// marked or pointed at until there are new pictures. Boards stay, and so do marks that are kept, unless their own window changes.
    /// - Parameter isCovered: Whether it happens behind what the person has in front, see `changesBehind(_:)`.
    func screenChanges(_ window: ChangedWindow = .front, isCovered: Bool = false) {
        if isCovered, areTheirMarksUp || keeper.knowsWindows { return changesBehind(window) }
        lookAway()
        forgetTheRest()
        removeMarks()
        answer.isPointing = false
        keeper.screenChanged()
        switch window {
        case .front: keeper.stepped(in: nil)
        case let .numbered(number): keeper.stepped(in: number)
        case .none: break
        }
        (screens, answer.pictures, onPoint, onMark, onDraw) = ([], [], nil, nil, nil)
    }

    /// What they have in front is as it was in the pictures. So what is marked there stays, and what waits for its words still comes. Only what stands in the
    /// window that changes goes, and nothing new is marked: the next pictures show that window alone.
    private func changesBehind(_ window: ChangedWindow) {
        lookAway()
        answer.isBlind = true
        guard case let .numbered(number) = window else { return }
        keeper.stepped(in: number)
        changesMarks { $0.map { $0.erasing(keeper.marks(on: $0, in: number)) } }
        keeper.changed(to: screens)
        answer.queue.drops { job in
            switch job.kind {
            case let .mark(layer, index): !screens.contains { $0.layer == layer && $0.left.contains(index) }
            case let .point(target): spot(of: target).map { keeper.stands($0.0, in: number) } ?? false
            case .wipe: false
            }
        }
    }
}
