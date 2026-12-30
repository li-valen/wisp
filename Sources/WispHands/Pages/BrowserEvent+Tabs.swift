import CoreGraphics
import Foundation
import WispHandsCore

/// One tab of one window of a browser, whatever lies in front of it.
struct TabRef: Hashable, Sendable {
    /// As the browser itself has named it, so that it knows it again: Chromium names tabs and windows by a text, Safari its windows by a number and its tabs by
    /// their place from the left, which changes when others are closed. So the address of the page is compared before anything happens there.
    enum Key: Hashable, Sendable { case text(String), number(Int32), place(Int32) }

    let kind: BrowserKind
    let process: pid_t
    let window: Key, tab: Key
}

/// A window of a browser and what it shows.
struct BrowserWindow: Equatable, Sendable {
    let shown: TabRef
    /// In Quartz points. Nil when the browser does not say.
    let frame: CGRect?
    let address: String, title: String
}

/// Questions about windows and tabs, and opening a tab. None of them brings anything forward.
extension BrowserEvent {
    static func run(_ script: String, in tab: TabRef) -> NSAppleEventDescriptor {
        let script = NSAppleEventDescriptor(string: script)
        switch tab.kind {
        case .safari:
            let event = event("sfri", "dojs", tab.process)
            event.setParam(script, forKeyword: result)
            event.setParam(self.tab(tab), forKeyword: code("dcnm"))
            return event
        case .chromium:
            let event = event("CrSu", "ExJa", tab.process)
            event.setParam(self.tab(tab), forKeyword: result)
            event.setParam(script, forKeyword: code("JvSc"))
            return event
        }
    }

    static func get(_ what: NSAppleEventDescriptor, _ process: pid_t) -> NSAppleEventDescriptor {
        let event = event("core", "getd", process)
        event.setParam(what, forKeyword: result)
        return event
    }

    static func set(_ what: NSAppleEventDescriptor, to value: NSAppleEventDescriptor, _ process: pid_t) -> NSAppleEventDescriptor {
        let event = event("core", "setd", process)
        event.setParam(what, forKeyword: result)
        event.setParam(value, forKeyword: code("data"))
        return event
    }

    /// A new tab at the end of that window. In Chromium it is the one that the window shows then, in Safari it stays behind the others.
    static func open(_ address: String, in window: TabRef.Key, _ kind: BrowserKind, _ process: pid_t) -> NSAppleEventDescriptor {
        let event = event("core", "crel", process), facts = NSAppleEventDescriptor.record(), place = NSAppleEventDescriptor.record()
        event.setParam(NSAppleEventDescriptor(typeCode: code(tabType(kind))), forKeyword: code("kocl"))
        place.setDescriptor(all(tabType(kind), of: named("cwin", window)), forKeyword: code("kobj"))
        place.setDescriptor(NSAppleEventDescriptor(enumCode: code("end ")), forKeyword: code("kpos"))
        event.setParam(place.coerce(toDescriptorType: code("insl")) ?? place, forKeyword: code("insh"))
        facts.setDescriptor(NSAppleEventDescriptor(string: address), forKeyword: code(addressCode(kind)))
        event.setParam(facts, forKeyword: code("prdt"))
        return event
    }

    // MARK: - Things

    static func tab(_ tab: TabRef) -> NSAppleEventDescriptor { named(tabType(tab.kind), tab.tab, of: named("cwin", tab.window)) }

    static func named(_ type: String, _ key: TabRef.Key, of owner: NSAppleEventDescriptor = .null()) -> NSAppleEventDescriptor {
        switch key {
        case let .text(text): return specifier(type, form: "ID  ", NSAppleEventDescriptor(string: text), of: owner)
        case let .number(number): return specifier(type, form: "ID  ", NSAppleEventDescriptor(int32: number), of: owner)
        case let .place(place): return specifier(type, form: "indx", NSAppleEventDescriptor(int32: place), of: owner)
        }
    }

    static func all(_ type: String, of owner: NSAppleEventDescriptor = .null()) -> NSAppleEventDescriptor {
        var every = code("all ")
        let which = NSAppleEventDescriptor(descriptorType: code("abso"), bytes: &every, length: MemoryLayout.size(ofValue: every))
        return specifier(type, form: "indx", which ?? .null(), of: owner)
    }

    /// The tab that a window shows.
    static func shown(_ kind: BrowserKind, of window: NSAppleEventDescriptor) -> NSAppleEventDescriptor { property(kind == .safari ? "cTab" : "acTa", of: window) }

    static func tabType(_ kind: BrowserKind) -> String { kind == .safari ? "bTab" : "CrTb" }
    static func addressCode(_ kind: BrowserKind) -> String { kind == .safari ? "pURL" : "URL " }

    private static func event(_ suite: String, _ name: String, _ process: pid_t) -> NSAppleEventDescriptor {
        NSAppleEventDescriptor(
            eventClass: code(suite), eventID: code(name), targetDescriptor: NSAppleEventDescriptor(processIdentifier: process),
            returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID)
        )
    }

    // MARK: - Answers

    /// What a reply holds. Throws what the browser has answered instead.
    static func value(in reply: NSAppleEventDescriptor, from kind: BrowserKind) throws -> NSAppleEventDescriptor {
        if let number = reply.paramDescriptor(forKeyword: code("errn"))?.int32Value, number != 0 { throw trouble(Int(number), kind) }
        guard let value = reply.paramDescriptor(forKeyword: result) else { throw PageTrouble.failed(0) }
        return value
    }

    static func list(_ value: NSAppleEventDescriptor) -> [NSAppleEventDescriptor] {
        guard value.descriptorType == code("list") else { return [value] }
        guard value.numberOfItems > 0 else { return [] }
        return (1...value.numberOfItems).compactMap { value.atIndex($0) }
    }

    /// The name of a window or tab, to use it again.
    static func key(_ value: NSAppleEventDescriptor) -> TabRef.Key? {
        let numbers = ["long", "shor", "comp", "magn", "doub"].map(code)
        if numbers.contains(value.descriptorType) { return .number(value.int32Value) }
        return value.stringValue.flatMap { $0.isEmpty || $0.utf8.count > 64 ? nil : .text($0) }
    }

    /// Four small numbers as QuickDraw had them, or a list from the left.
    static func frame(_ value: NSAppleEventDescriptor) -> CGRect? {
        let sides: [Double]
        if value.descriptorType == code("qdrt"), value.data.count == 8 {
            let all = value.data.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }.map { Double($0) }
            sides = [all[1], all[0], all[3], all[2]]
        } else {
            sides = list(value).map { Double($0.int32Value) }
        }
        guard sides.count == 4, sides[2] > sides[0], sides[3] > sides[1] else { return nil }
        return CGRect(x: sides[0], y: sides[1], width: sides[2] - sides[0], height: sides[3] - sides[1])
    }

    /// Which tab of which window a new one is.
    static func made(_ thing: NSAppleEventDescriptor) -> TabRef.Key? {
        guard let name = thing.forKeyword(code("seld")), let form = thing.forKeyword(code("form"))?.enumCodeValue else { return nil }
        if form == code("indx") { return .place(name.int32Value) }
        return form == code("ID  ") ? key(name) : nil
    }
}
