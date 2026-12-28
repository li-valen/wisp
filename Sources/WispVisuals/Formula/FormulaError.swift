import Foundation

/// Why a formula cannot be used. The words are for Claude, who gets them with the next question and can write the line again.
public enum FormulaError: Error, Equatable, Sendable, LocalizedError {
    case empty
    case tooLong
    case unexpected(String)
    case unclosed
    case unknownName(String)
    /// A name that means itself, straight or through others.
    case circular(String)
    case wrongArguments(String)
    /// A place where a number was needed, or the other way round.
    case notANumber(String)
    case notAPlace(String)
    case noDerivative(String)
    /// `e` could be Euler's number here, or the thing on the board that is called that.
    case unclearEpsilon
    case tooManyTerms

    public var errorDescription: String? {
        switch self {
        case .empty: return "there is nothing in it"
        case .tooLong: return "it is too long or takes too long to work out"
        case let .unexpected(text): return "\"\(text)\" does not belong there"
        case .unclosed: return "a bracket is missing"
        case let .unknownName(name): return "nothing on the board is called \(name)"
        case let .circular(name): return "\(name) is defined by itself"
        case let .wrongArguments(name): return "\(name) takes something else in its brackets"
        case let .notANumber(name): return "\(name) is a place, and a number is needed"
        case let .notAPlace(name): return "\(name) is a number, and a place is needed"
        case let .noDerivative(name): return "\(name) has no derivative here"
        case .unclearEpsilon: return "e is Euler's number in one line and a thing on the board in another. Call the thing eps, or write exp(2) for the power"
        case .tooManyTerms: return "a sum has at most \(Program.mostTerms) terms"
        }
    }
}
