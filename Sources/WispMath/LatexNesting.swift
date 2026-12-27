/// Bounds how deep LaTeX nests. Its parsers and renderers recurse, so a hostile formula could overflow their stack.
///
/// Counts what is still open at each point: groups, optional arguments, and commands that wait for an argument, since
/// each `\sqrt` of `\sqrt\sqrt\sqrt x` takes the next as its own. It does not know which commands take none, so a symbol
/// such as `\alpha` counts until the character after it.
public struct LatexNesting {
    /// The most levels that are safe. SwiftMath recurses too, so its stack sets this and not ours.
    public static let maxDepth = 40

    private enum Frame: Equatable {
        case group, bracket
        /// The rest of a group after `\over`, which is one argument.
        case tail
        case command(missing: Int)
    }

    private static let openers: Set<String> = ["left", "mleft", "begin"]
    private static let closers: Set<String> = ["right", "mright", "end"]
    private static let infixes: Set<String> = ["over", "atop", "choose", "brack", "brace"]
    private static let twoArguments: Set<String> = [
        "frac", "cfrac", "dfrac", "tfrac", "binom", "dbinom", "tbinom", "overset", "underset", "stackrel", "braket",
        "color", "textcolor", "colorbox", "enclose", "raisebox",
    ]

    private var frames: [Frame] = []
    /// True where a "[" opens an optional argument.
    private var mayTakeOption = false

    public static func isSafe(_ latex: String) -> Bool {
        var nesting = LatexNesting()
        var rest = latex.unicodeScalars[...]
        while let scalar = rest.popFirst() {
            if scalar == "\\" {
                nesting.read(command: takeName(&rest))
            } else if scalar != " " {
                nesting.read(scalar)
            }
            if nesting.frames.count > maxDepth { return false }
        }
        return true
    }

    /// The name after a backslash: ASCII letters, or any one other character.
    private static func takeName(_ rest: inout Substring.UnicodeScalarView) -> String {
        let letters = rest.prefix { $0.isASCII && $0.properties.isAlphabetic }
        let name = letters.isEmpty ? rest.prefix(1) : letters
        rest = rest[name.endIndex...]
        return String(name)
    }

    private mutating func read(command name: String) {
        mayTakeOption = true
        if Self.openers.contains(name) {
            frames.append(.group)
        } else if Self.closers.contains(name) {
            closeGroup() // The delimiter or the name that follows completes it.
        } else if Self.infixes.contains(name) {
            frames.append(.tail)
        } else if name == "\\" {
            dropCommands()
        } else {
            frames.append(.command(missing: Self.twoArguments.contains(name) ? 2 : 1))
        }
    }

    private mutating func read(_ scalar: Unicode.Scalar) {
        let mayTakeOption = mayTakeOption
        self.mayTakeOption = false
        switch scalar {
        case "{": frames.append(.group)
        case "}":
            closeGroup()
            completeArgument()
        case "[" where mayTakeOption: frames.append(.bracket)
        case "]" where closeBracket(): self.mayTakeOption = true
        case "&": dropCommands()
        default: completeArgument()
        }
    }

    /// Counts one argument for the innermost command. A command that has all of its own is itself an argument.
    private mutating func completeArgument() {
        while case let .command(missing)? = frames.last {
            frames.removeLast()
            if missing > 1 { return frames.append(.command(missing: missing - 1)) }
        }
    }

    /// A cell or a row ends, and with it every command that still waits.
    private mutating func dropCommands() {
        while case .command? = frames.last { frames.removeLast() }
    }

    private mutating func closeGroup() {
        guard let start = frames.lastIndex(of: .group) else { return }
        frames.removeSubrange(start...)
    }

    /// False when no optional argument is open in this group, so the "]" is an ordinary character.
    private mutating func closeBracket() -> Bool {
        guard let start = frames.lastIndex(where: { $0 == .bracket || $0 == .group }), frames[start] == .bracket else {
            return false
        }
        frames.removeSubrange(start...)
        return true
    }
}
