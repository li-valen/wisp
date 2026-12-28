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
        answer.pictures = pictures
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
    /// - Parameter isCovered: Whether it happens behind what the person has in front. Marks that stay for them, and not for the guest who is answered, are in
    ///   nobody's way then.
    func screenChanges(_ window: ChangedWindow = .front, isCovered: Bool = false) {
        if isCovered, areTheirMarksUp {
            if case let .numbered(number) = window { keeper.stepped(in: number) }
            return
        }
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
}
