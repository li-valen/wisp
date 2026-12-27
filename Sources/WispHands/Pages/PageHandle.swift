import ApplicationServices
import WispHandsCore

/// A live element of a web page. One trip for each: places are left out, because they cost WebKit twice the time.
extension AXHandle: PageElement {
    private static let pageAttributes = [
        kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute, kAXURLAttribute,
        "AXColumnIndexRange", kAXChildrenAttribute,
    ]

    /// The value of a password field are dots here, as many as it has letters. `PageWalk` drops them.
    public func facts() throws -> PageFacts<AXHandle> {
        let values = try values(of: Self.pageAttributes)
        func text(_ index: Int) -> String { AXValues.text(values[index]) ?? "" }
        let node = PageNode(
            role: text(0), kind: text(1), name: text(2).isEmpty ? text(3) : text(2), text: text(4), address: text(5),
            column: Self.start(of: values[6])
        )
        return PageFacts(node: node, children: (values[7] as? [AXUIElement] ?? []).map(AXHandle.init))
    }

    public func rows() throws -> [AXHandle] { (try value(of: kAXRowsAttribute) as? [AXUIElement] ?? []).map(AXHandle.init) }

    public func left() throws -> Double? {
        var place = CGPoint.zero
        guard let value = try value(of: kAXPositionAttribute), CFGetTypeID(value) == AXValueGetTypeID(),
              AXValueGetValue(value as! AXValue, .cgPoint, &place) else { return nil }  // the type was just checked
        return place.x
    }

    public func plainText() throws -> String? {
        guard let range = try answer(to: "AXTextMarkerRangeForUIElement", about: element) else { return nil }
        return AXValues.text(try answer(to: "AXStringForTextMarkerRange", about: range))
    }

    /// Nil when the app does not know the question.
    private func answer(to question: String, about value: CFTypeRef) throws -> CFTypeRef? {
        var answer: CFTypeRef?
        let error = AXUIElementCopyParameterizedAttributeValue(element, question as CFString, value, &answer)
        if [.noValue, .parameterizedAttributeUnsupported, .attributeUnsupported].contains(error) { return nil }
        try Self.check(error)
        return answer
    }

    private static func start(of value: CFTypeRef?) -> Int {
        var range = CFRange()
        guard let value, CFGetTypeID(value) == AXValueGetTypeID(), AXValueGetValue(value as! AXValue, .cfRange, &range) else { return 0 }
        return range.location
    }
}
