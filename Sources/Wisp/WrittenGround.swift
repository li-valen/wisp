import Combine
import CoreGraphics

/// What else of Wisp's is on the screens while a slip stands beside the ember. Everything is in AppKit global coordinates.
struct WrittenGround: Equatable {
    /// What was circled, what the answer marks and what is kept. With the sound off, the person has to look at that and at the slip.
    var marks: [CGRect] = []
    /// Boards, the panel, and the other windows of Wisp's. They are large, and the corner of one may have to do.
    var papers: [CGRect] = []
    /// What the ember steps off as well while it writes. A slip is not wide enough to reach out of a board or the panel by itself.
    var cleared: [CGRect] = []
    /// The lines under the pictures that can move. The ember always steps off these: the pointer that presses a button there is right beside it.
    var controls: [CGRect] = []
    /// Something is drawn with these words in a moment. They come up beside that, and nowhere else before.
    var isBeforeMark = false

    func with(circled: [CGRect]) -> WrittenGround {
        WrittenGround(marks: marks + circled, papers: papers, cleared: cleared, controls: controls, isBeforeMark: isBeforeMark)
    }

    /// Where the ember stands beside the pointer. Off a board or the panel it goes to a side where the largest slip has room as well.
    func home(beside pointer: CGPoint, in screen: CGRect, clearOf circled: [CGRect]) -> CGPoint {
        let slip = CGSize(width: CompanionMetrics.stageSize.width / 2, height: CompanionMetrics.bubbleHalfHeight * 2)
        return CompanionMotion.home(beside: pointer, in: screen, clearOf: circled + cleared + controls, leavingRoomFor: cleared.isEmpty ? .zero : slip)
    }
}

extension Drawings {
    /// Each slip with what is there when it comes, and once more when that changes. Without a slip only the controls of the boards are looked up.
    func ground(under slips: some Publisher<WrittenVoice.Slip?, Never>) -> some Publisher<(slip: WrittenVoice.Slip?, ground: WrittenGround), Never> {
        let marked = $screens.combineLatest(keeper.$kept) { screens, kept in screens + kept.filter(\.isInSight).map(\.screen) }
        return slips.combineLatest(marked, $boards, $ownWindows.combineLatest($holdsWords))
            .map { [weak self] slip, marked, boards, others in
                let controls = self?.controls(on: boards) ?? []
                guard let slip else { return (nil, WrittenGround(controls: controls)) }
                let papers = boards.map(\.frame) + [self?.panelFrame()].compactMap { $0 } + others.0.values
                // The person's own words only stand there for a moment, and the ember is to stay where they ask.
                // The label of the last mark can be further away from it.
                let marks = marked.map(\.seenOnly).flatMap(\.markedAreas) + [self?.answer.rest].compactMap { $0 }
                return (slip, WrittenGround(
                    marks: marks + controls, papers: papers, cleared: slip.isQuestion ? [] : papers, controls: controls,
                    isBeforeMark: !slip.isQuestion && self?.isBeforeMark == true
                ))
            }
            .removeDuplicates { $0 == $1 }
    }
}
