import CoreGraphics
import WispCore

/// Whether the person has done a step of a guide.
///
/// "Done" by mistake is worse than waiting a little longer, so whatever is not certain is `unknown`.
public enum StepProof: Equatable, Sendable {
    case done, notYet
    /// They are somewhere else, and what the step is about is not there any more.
    case elsewhere
    case unknown

    /// What was heard since the step was shown. Never what somebody has typed.
    public enum Sign: Equatable, Sendable {
        /// In Quartz global points.
        case click(at: CGPoint, count: Int, isRight: Bool)
        case drag(from: CGPoint, to: CGPoint)
        /// They pressed Return in the field, as its app says, or went on to another one.
        case leftField
        /// Nothing has happened for this long.
        case rest(Duration)
    }

    /// What a step is about, and what the window was like when it was shown.
    public struct Step: Equatable, Sendable {
        public let ends: [GuideEnd]
        /// Nil if the list had none there. Then only the place counts.
        public let control: NamedControl?
        /// What is marked, in Quartz global points.
        public let place: CGRect?
        public let before: ElementList

        public init(ends: [GuideEnd], control: NamedControl?, place: CGRect?, before: ElementList) {
            (self.ends, self.control, self.place, self.before) = (ends, control, place, before)
        }
    }

    /// - Parameters:
    ///   - signs: In their order.
    ///   - now: The list after them. Nil if nobody has looked yet.
    public static func of(_ step: Step, after signs: [Sign], now: ElementList?) -> StepProof { .unknown }
}
