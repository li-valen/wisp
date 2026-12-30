import Foundation
import WispHandsCore

/// What Wisp asks of a browser: to run a script of its own in a page. `PageScript`, `PageEyes` and `TabEyes` only read, `PageMoves` carries out a step. For steps in a window
/// that is not in front, BrowserEvent+Tabs asks which windows and tabs there are, and opens one. The codes are those of the browsers' scripting dictionaries (Safari 26.6, Chrome 159).
enum BrowserEvent {
    /// Safari: "do JavaScript ... in document 1". Chrome and its like: "execute active tab of window 1 javascript ...".
    static func run(_ script: String, in kind: BrowserKind, _ process: pid_t) -> NSAppleEventDescriptor {
        let (suite, name) = kind == .safari ? ("sfri", "dojs") : ("CrSu", "ExJa")
        let event = NSAppleEventDescriptor(
            eventClass: code(suite), eventID: code(name), targetDescriptor: NSAppleEventDescriptor(processIdentifier: process),
            returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID)
        )
        let script = NSAppleEventDescriptor(string: script)
        switch kind {
        case .safari:
            event.setParam(script, forKeyword: result)
            event.setParam(first("docu"), forKeyword: code("dcnm"))
        case .chromium:
            event.setParam(property("acTa", of: first("cwin")), forKeyword: result)
            event.setParam(script, forKeyword: code("JvSc"))
        }
        return event
    }

    /// What a reply holds. It carries an error of the browser as a number.
    static func answer(in reply: NSAppleEventDescriptor, from kind: BrowserKind) throws -> String {
        if let number = reply.paramDescriptor(forKeyword: code("errn"))?.int32Value, number != 0 { throw trouble(Int(number), kind) }
        guard let answer = reply.paramDescriptor(forKeyword: result)?.stringValue, !answer.isEmpty else { throw PageTrouble.failed(0) }
        return answer
    }

    static func trouble(_ number: Int, _ kind: BrowserKind) -> PageTrouble {
        switch (number, kind) {
        case (8, .safari), (12, .chromium): return .settingOff
        case (13, .chromium): return .refused
        case (errAEEventNotPermitted, _): return .notAllowed
        case (-1744, _): return .unanswered  // errAEEventWouldRequireUserConsent
        case (errAETimeout, _): return .tookTooLong
        default: return .failed(number)
        }
    }

    /// The direct object of a question, and the answer in a reply.
    static let result = code("----")

    static func first(_ type: String) -> NSAppleEventDescriptor {
        specifier(type, form: "indx", NSAppleEventDescriptor(int32: 1), of: .null())
    }

    static func property(_ name: String, of owner: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        specifier("prop", form: "prop", NSAppleEventDescriptor(typeCode: code(name)), of: owner)
    }

    static func specifier(
        _ type: String, form: String, _ data: NSAppleEventDescriptor, of owner: NSAppleEventDescriptor
    ) -> NSAppleEventDescriptor {
        let record = NSAppleEventDescriptor.record()
        record.setDescriptor(NSAppleEventDescriptor(typeCode: code(type)), forKeyword: code("want"))
        record.setDescriptor(owner, forKeyword: code("from"))
        record.setDescriptor(NSAppleEventDescriptor(enumCode: code(form)), forKeyword: code("form"))
        record.setDescriptor(data, forKeyword: code("seld"))
        return record.coerce(toDescriptorType: code("obj ")) ?? record
    }

    static func code(_ text: String) -> FourCharCode { text.utf8.reduce(0) { $0 << 8 | FourCharCode($1) } }
}
