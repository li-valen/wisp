import Foundation

/// Speaks the Model Context Protocol with one program over its input and output: one JSON message in each line.
/// https://modelcontextprotocol.io/specification
///
/// Only the words of the protocol are in here. What is asked for goes to the running Wisp.
public final class McpSession: @unchecked Sendable {  // everything that changes is guarded by `lock`
    /// The first is the newest one that was looked at. Nothing that Wisp uses differs between them.
    static let versions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]

    private enum Code { static let unreadable = -32700, invalid = -32600, unknownMethod = -32601, unknownTool = -32602 }

    private let version: String
    private let door: any DoorCalling
    private let write: @Sendable (Data) -> Void
    private let lock = NSLock()
    private var sender = DoorSender(name: "")
    /// Calls that were not answered yet, by the number that the other side gave them.
    private var running: [String: Int] = [:]

    /// - Parameters:
    ///   - version: Wisp's own.
    ///   - write: Gets each answer, a line without its end. Called from several threads.
    public init(version: String, door: any DoorCalling, write: @escaping @Sendable (Data) -> Void) {
        (self.version, self.door, self.write) = (version, door, write)
    }

    public func take(_ line: Data) {
        guard let message = try? JSONSerialization.jsonObject(with: line) else { return fail(NSNull(), Code.unreadable, "This is no JSON.") }
        guard let message = message as? [String: Any], let method = message["method"] as? String else {
            // Answers to questions that Wisp never asks have no method, and need no answer.
            return (message as? [String: Any])?["id"] == nil ? fail(NSNull(), Code.invalid, "This is no message.") : ()
        }
        let details = message["params"] as? [String: Any] ?? [:]
        guard let id = message["id"], !(id is NSNull) else { return note(method, details) }
        answer(method, details, id)
    }

    /// What wants no answer.
    private func note(_ method: String, _ details: [String: Any]) {
        guard method == "notifications/cancelled", let id = details["requestId"] else { return }
        let call = lock.withLock { running.removeValue(forKey: Self.key(id)) }
        // A program with a short time limit gives up on the call and not on the task: it can still ask for the status.
        if let call, !Self.saysTimeIsUp(details["reason"]) { door.letGo(call) }
    }

    /// As the libraries write it that most programs are made with: "MCP error -32001: Request timed out", "request timeout".
    private static func saysTimeIsUp(_ reason: Any?) -> Bool {
        guard let reason = (reason as? String)?.lowercased() else { return false }
        return reason.contains("timed out") || reason.contains("timeout")
    }

    private func answer(_ method: String, _ details: [String: Any], _ id: Any) {
        switch method {
        case "initialize": reply(id, welcome(details))
        case "ping": reply(id, [:])
        case "tools/list": reply(id, ["tools": McpTools.all.map(Self.described)])
        case "tools/call": call(details, id)
        default: fail(id, Code.unknownMethod, "Wisp does not know \(method).")
        }
    }

    // MARK: - Getting to know each other

    private func welcome(_ details: [String: Any]) -> [String: Any] {
        let client = details["clientInfo"] as? [String: Any]
        if let name = client?["name"] as? String { lock.withLock { sender = DoorSender(name: name) } }
        let theirs = details["protocolVersion"] as? String
        return [
            "protocolVersion": theirs.flatMap { Self.versions.contains($0) ? $0 : nil } ?? Self.versions[0],
            "capabilities": ["tools": [String: Any]()],
            "serverInfo": ["name": "wisp", "title": "Wisp", "version": version],
            "instructions": McpTools.instructions,
        ]
    }

    private static func described(_ tool: McpTools.Tool) -> [String: Any] {
        let fields = tool.argument.map { argument -> [String: Any] in
            var field: [String: Any] = ["type": argument.isList ? "array" : "string", "description": argument.about]
            if argument.isList { field["items"] = ["type": "string"] }
            return [argument.name: field]
        }
        return [
            "name": tool.name, "title": tool.title, "description": tool.about,
            "inputSchema": ["type": "object", "properties": fields ?? [:], "required": tool.argument.map { [$0.name] } ?? []] as [String: Any],
            "annotations": ["title": tool.title, "readOnlyHint": tool.changesNothing],
        ]
    }

    // MARK: - Tools

    private func call(_ details: [String: Any], _ id: Any) {
        let name = details["name"] as? String ?? ""
        guard McpTools.all.contains(where: { $0.name == name }) else { return fail(id, Code.unknownTool, "There is no tool \(name).") }
        switch McpTools.wish(name, details["arguments"] as? [String: Any] ?? [:]) {
        case let .failure(refusal): reply(id, Self.result([.text(refusal.words)], hasFailed: true))
        case let .success(wish): ask(wish, Self.key(id), id)
        }
    }

    private func ask(_ wish: DoorWish, _ key: String, _ id: Any) {
        nonisolated(unsafe) let id = id  // a number or a string that nobody changes
        // Held until the call is noted, because its answer may be faster.
        lock.withLock {
            running[key] = door.call(wish, by: sender, patience: McpTools.patience) { [weak self] answer in
                guard let self, lock.withLock({ self.running.removeValue(forKey: key) }) != nil else { return }
                reply(id, Self.result(answer.parts, hasFailed: answer.hasFailed))
            }
        }
    }

    private static func result(_ parts: [DoorPart], hasFailed: Bool) -> [String: Any] {
        let content = parts.map { part -> [String: Any] in
            switch part {
            case let .text(text): ["type": "text", "text": text]
            case let .jpeg(data): ["type": "image", "data": data.base64EncodedString(), "mimeType": "image/jpeg"]
            }
        }
        return ["content": content, "isError": hasFailed]
    }

    // MARK: - Writing

    /// 1 and "1" are two different numbers.
    private static func key(_ id: Any) -> String { id is String ? "\"\(id)\"" : "\(id)" }

    private func reply(_ id: Any, _ result: [String: Any]) { send(["jsonrpc": "2.0", "id": id, "result": result]) }

    private func fail(_ id: Any, _ code: Int, _ words: String) {
        send(["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": words] as [String: Any]])
    }

    private func send(_ message: [String: Any]) {
        // Everything in it comes from here or was JSON before.
        guard let line = try? JSONSerialization.data(withJSONObject: message, options: [.withoutEscapingSlashes]) else { return }
        write(line)
    }
}
