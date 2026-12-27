import ApplicationServices
import WispHandsCore

extension AXHandle: ScrollingNode {
    public func scrollPosition(isVertical: Bool) throws -> Double? {
        let bar = try handle(isVertical ? kAXVerticalScrollBarAttribute : kAXHorizontalScrollBarAttribute)
        return (try bar?.value(of: kAXValueAttribute) as? NSNumber)?.doubleValue
    }
}
