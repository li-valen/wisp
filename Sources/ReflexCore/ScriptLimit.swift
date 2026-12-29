import Foundation
import JavaScriptCore

/// Ends a script that never calls anything, such as `for(;;);`. JavaScriptCore can do that, and its headers do not say so: without it no script runs.
final class ScriptLimit: @unchecked Sendable {  // `hasToEnd` may be asked from any thread, and nothing changes
    private typealias Ask = @convention(c) (JSContextRef?, UnsafeMutableRawPointer?) -> Bool
    private typealias SetLimit = @convention(c) (JSContextGroupRef?, Double, Ask?, UnsafeMutableRawPointer?) -> Void

    private static let setLimit = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "JSContextGroupSetExecutionTimeLimit").map { unsafeBitCast($0, to: SetLimit.self) }
    private static let slice = 0.02

    private let hasToEnd: () -> Bool

    private init(_ hasToEnd: @escaping () -> Bool) { self.hasToEnd = hasToEnd }

    /// Asks again and again while a script runs whether it has to end. False if that is not possible.
    static func watch(_ context: JSContext, _ hasToEnd: @escaping () -> Bool) -> ScriptLimit? {
        guard setLimit != nil else { return nil }
        let limit = ScriptLimit(hasToEnd)
        limit.set(JSContextGetGroup(context.jsGlobalContextRef))
        return limit
    }

    /// It asks once and never again, so whoever is asked sets it anew.
    private func set(_ group: JSContextGroupRef?) {
        Self.setLimit?(group, Self.slice, { context, me in
            guard let me else { return true }
            let limit = Unmanaged<ScriptLimit>.fromOpaque(me).takeUnretainedValue()
            if limit.hasToEnd() { return true }
            limit.set(JSContextGetGroup(context))
            return false
        }, Unmanaged.passUnretained(self).toOpaque())
    }
}
