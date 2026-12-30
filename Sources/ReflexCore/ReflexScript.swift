import Foundation
import JavaScriptCore
import LiveWatchCore
import WispHandsCore

/// Runs one program: a new JavaScript context with the functions of `Reflex` and nothing else, on the thread that calls this. No network, no files, no timers, and
/// no text of a page is ever run.
final class ReflexScript {
    private let reflex: Reflex
    private let context: JSContext
    private var looks: [Look] = []
    /// Why it is over. Once this is set every function throws again, whatever the script catches.
    private var over: ReflexEnd?
    /// A whole move came to its end by itself.
    private var isQuiet = false

    private let desk: SolverDesk?

    /// - Parameter desk: For `play` and `advise`. Without it a program has neither.
    init?(_ reflex: Reflex, desk: SolverDesk? = nil) {
        guard let context = JSContext() else { return nil }
        (self.reflex, self.context, self.desk) = (reflex, context, desk)
    }

    /// - Parameter hasToEnd: Asked every 20 ms, from this thread, for a script that never calls anything.
    func run(_ script: String, unless hasToEnd: @escaping () -> Bool) -> ReflexEnd {
        guard let limit = ScriptLimit.watch(context, hasToEnd) else { return .refused(.noPictures) }
        for name in ["eval", "Function", "console", "WebAssembly"] { context.globalObject.deleteProperty(name) }
        install()
        // Claude writes "await" now and then. Everything waits by itself.
        let program = script.replacingOccurrences(of: #"\bawait\s+"#, with: "", options: .regularExpression)
        let value = withExtendedLifetime(limit) { context.evaluateScript("(function(){\(program)\n})()") }
        return end(value)
    }

    private func end(_ value: JSValue?) -> ReflexEnd {
        if let over { return over }
        if let mistake = context.exception {
            do { try reflex.check() } catch let over as Over { return over.end } catch { return .stopped }  // it was ended from outside
            let kind = mistake.forProperty("name")?.toString() ?? "Error"
            return .broken(kind.count <= 20 && kind.allSatisfy(\.isLetter) ? kind : "Error")
        }
        if let value, value.isString, let words = value.toString() { return .finished(say: String(words.prefix(300))) }
        return isQuiet ? .quiet : .finished(say: nil)
    }

    // MARK: - The functions

    private func install() {
        set("look") { [unowned self] in try look(at: $0) }
        set("see") { [unowned self] in thing(try reflex.see(try look($0.first), in: area($0, 1))) }
        set("all") { [unowned self] in list(try reflex.all(try look($0.first), in: area($0, 1)).map { self.thing($0) }) }
        set("text") { [unowned self] in thing(try found($0)) }
        set("texts") { [unowned self] in list(try reflex.texts(in: area($0, 0)).map { self.thing($0) }) }
        set("read") { [unowned self] in JSValue(object: try reflex.read(in: area($0, 0)), in: context) }
        set("numbers") { [unowned self] in list(try reflex.numbers(in: area($0, 0)).map { self.thing($0) }) }
        set("lights") { [unowned self] in list(try reflex.lights(in: area($0, 0)).map { self.thing($0) }) }
        set("change") { [unowned self] in thing(try reflex.change(in: area($0, 0))) }
        set("go") { [unowned self] in JSValue(bool: try reflex.go(in: area($0, 0)), in: context) }
        set("click") { [unowned self] in try click($0) }
        set("key") { [unowned self] in try key($0) }
        set("type") { [unowned self] in try reflex.type($0.first?.toString() ?? ""); return nil }
        set("pause") { [unowned self] in try reflex.pause($0.first?.toDouble() ?? 0); return nil }
        installMoves()
    }

    private func installMoves() {
        if let desk {
            set("play") { [unowned self] in try ask(desk, .play, $0) }
            set("advise") { [unowned self] in try ask(desk, .advise, $0) }
        }
        set("each") { [unowned self] all in
            // each(640,312), each("red") and each(look(640,312)) all mean the same.
            let isPlace = all.count > 1 && all[0].isNumber, look = try isPlace ? sample(all) : look(all.first)
            let place = isPlace ? (x: Int(all[0].toInt32()), y: Int(all[1].toInt32())) : nil
            return try move { try reflex.each(look, at: place, in: area(all, isPlace ? 2 : 1)) }
        }
        set("order") { [unowned self] all in try move { try reflex.order(in: area(all, 0)) } }
        set("repeat") { [unowned self] all in try move { try reflex.repeatLights(in: area(all, 0)) } }
        set("signal") { [unowned self] all in
            let look = try all.first.flatMap { $0.isUndefined || $0.isArray ? nil : try look($0) }
            return try move { try reflex.signal(look, in: area(all, look == nil ? 0 : 1)) }
        }
        set("recall") { [unowned self] all in try move { try reflex.recall(in: area(all, 0)) } }
        set("tap") { [unowned self] all in
            let words = try found(all)
            try reflex.click([words.box], called: words.text)
            return JSValue(bool: true, in: context)
        }
    }

    /// Everything in the call goes along as data, so nothing of it is run here. Once a puzzle is solved the program is through.
    private func ask(_ desk: SolverDesk, _ call: SolverDesk.Call, _ all: [JSValue]) throws -> JSValue? {
        guard let value = all.first, value.isObject, let json = context.objectForKeyedSubscript("JSON")?.invokeMethod("stringify", withArguments: [value])?.toString() else { throw WrongCall() }
        if let words = try desk.answer(call, json, with: reflex) { throw Over(end: .finished(say: words)) }
        return nil
    }

    /// A whole move ends when nothing comes any more, and the program goes on behind it.
    private func move(_ work: () throws -> Void) throws -> JSValue? {
        do { try reflex.playing(work) } catch let over as Over where over.end == .quiet { isQuiet = true }
        return nil
    }

    private func set(_ name: String, _ work: @escaping ([JSValue]) throws -> JSValue?) {
        let function: @convention(block) () -> JSValue? = { [unowned self] in
            let arguments = JSContext.currentArguments() as? [JSValue] ?? []
            do {
                if let over { throw Over(end: over) }
                return try work(arguments) ?? JSValue(undefinedIn: context)
            } catch is WrongCall {
                context.exception = context.evaluateScript("new TypeError()")
            } catch is Reflex.NothingThere {
                context.exception = context.evaluateScript("new RangeError()")
            } catch {
                over = (error as? Over)?.end ?? .stopped
                context.exception = JSValue(newErrorFromMessage: "over", in: context)
            }
            return JSValue(undefinedIn: context)
        }
        context.setObject(function, forKeyedSubscript: name as NSString)
    }

    /// Something in the call makes no sense, such as a color that nobody knows. That is a mistake in the program.
    private struct WrongCall: Error {}

    // MARK: - From JavaScript

    /// An area at the end of a call: [x, y, w, h]. Without one it is all of the window.
    private func area(_ all: [JSValue], _ index: Int) -> PixelRect {
        guard all.indices.contains(index), all[index].isArray, let sides = all[index].toArray() as? [Double], sides.count == 4, sides.allSatisfy(\.isFinite) else { return reflex.area }
        let whole = sides.map { Int(min(max($0, -100_000), 100_000)) }
        return PixelRect(x: whole[0], y: whole[1], width: whole[2], height: whole[3]).intersection(reflex.area) ?? reflex.area
    }

    private func look(at all: [JSValue]) throws -> JSValue? {
        looks.append(try sample(all))
        return JSValue(object: ["look": looks.count - 1], in: context)
    }

    private func sample(_ all: [JSValue]) throws -> Look {
        guard all.count > 1, let look = reflex.look(at: Int(all[0].toInt32()), Int(all[1].toInt32())) else { throw WrongCall() }
        return look
    }

    private func look(_ value: JSValue?) throws -> Look {
        guard let value else { throw WrongCall() }
        if value.isString, let text = value.toString() {
            if text.hasPrefix("#"), text.count == 7, let number = Int(text.dropFirst(), radix: 16) {
                return Look(color: PixelColor(red: number >> 16, green: number >> 8 & 255, blue: number & 255), isGuess: true)
            }
            guard let name = ColorName(text) else { throw WrongCall() }
            return Look(name: name)
        }
        guard let index = value.forProperty("look"), index.isNumber, looks.indices.contains(Int(index.toInt32())) else { throw WrongCall() }
        return looks[Int(index.toInt32())]
    }

    private func found(_ all: [JSValue]) throws -> SeenWords {
        guard let wanted = all.first, let key = wanted.toString(), !key.isEmpty else { throw WrongCall() }
        guard !wanted.isString else {
            let begins = try? NSRegularExpression(pattern: "(^|\\W)" + NSRegularExpression.escapedPattern(for: key), options: .caseInsensitive)
            return try reflex.text(key, in: area(all, 1)) { begins?.firstMatch(in: $0, range: NSRange($0.startIndex..., in: $0)) != nil }
        }
        // A regular expression with "g" would remember where it was.
        return try reflex.text(key, in: area(all, 1)) { text in
            wanted.setValue(0, forProperty: "lastIndex")
            return wanted.invokeMethod("test", withArguments: [text])?.toBool() ?? false
        }
    }

    private func click(_ all: [JSValue]) throws -> JSValue? {
        guard let first = all.first else { throw WrongCall() }
        if first.isNumber, all.count > 1 {
            try reflex.click([.around(Int(first.toInt32()), Int(all[1].toInt32()))])
        } else if first.isArray {
            let count = min(Int(first.forProperty("length")?.toInt32() ?? 0), ReflexLimits.clicks)
            let all = (0..<count).map { first.atIndex($0) }
            try reflex.click(try all.map(box), areNumbers: all.allSatisfy(isNumber))
        } else {
            try reflex.click([try box(first)], called: first.forProperty("text").flatMap { $0.isString ? $0.toString() : nil }, areNumbers: isNumber(first))
        }
        return nil
    }

    /// Whether `numbers()` has read it.
    private func isNumber(_ value: JSValue?) -> Bool { value?.forProperty("n")?.isNumber ?? false }

    private func box(_ value: JSValue?) throws -> PixelRect {
        guard let value, let x = value.forProperty("x"), let y = value.forProperty("y"), x.isNumber, y.isNumber else { throw WrongCall() }
        let side = { (name: String) in max(4, min(Int(value.forProperty(name)?.toInt32() ?? 0), 10_000)) }
        return PixelRect(x: Int(x.toInt32()) - side("w") / 2, y: Int(y.toInt32()) - side("h") / 2, width: side("w"), height: side("h"))
    }

    private static let plainKeys: Set<NamedKey> = [.enter, .tab, .space, .escape, .delete, .left, .right, .up, .down, .pageUp, .pageDown]

    private func key(_ all: [JSValue]) throws -> JSValue? {
        guard let name = all.first?.toString(), let chord = KeyChord(parsing: Self.keyNames[name.lowercased()] ?? name), chord.modifiers.isEmpty else { throw WrongCall() }
        if case let .named(key) = chord.key, !Self.plainKeys.contains(key) { throw WrongCall() }
        try reflex.key(chord)
        return nil
    }

    private static let keyNames = [" ": "space", "arrowleft": "left", "arrowright": "right", "arrowup": "up", "arrowdown": "down"]

    // MARK: - To JavaScript

    private func thing(_ box: PixelRect) -> JSValue { thing(box, [:]) }

    private func thing(_ words: SeenWords) -> JSValue {
        thing(words.box, ["text": words.text].merging(words.number.map { ["n": $0] } ?? [:]) { one, _ in one })
    }

    private func thing(_ box: PixelRect, _ more: [String: Any]) -> JSValue {
        JSValue(object: ["x": box.midX, "y": box.midY, "w": box.width, "h": box.height].merging(more) { one, _ in one }, in: context)
    }

    private func list(_ all: [JSValue]) -> JSValue { JSValue(object: all, in: context) }
}
