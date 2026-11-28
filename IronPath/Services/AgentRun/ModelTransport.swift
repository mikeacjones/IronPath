import Foundation

// MARK: - Transport seam

/// Sends one request to a language model and returns its reply.
///
/// Stateless: the caller owns the conversation. Throws only `TransportError` or
/// `CancellationError`. Implementations never retry.
nonisolated protocol ModelTransport: Sendable {
    func send(_ request: ModelRequest) async throws -> ModelReply
}

nonisolated struct ModelRequest: Sendable {
    var model: String
    var apiKey: String
    var system: String
    /// Never contains a system turn; starts with `.user`.
    var turns: [Turn]
    var tools: [ToolSpec] = []
    var toolChoice: ToolChoice = .auto
    var maxOutputTokens: Int
    var timeout: Duration
}

nonisolated enum ToolChoice: Equatable, Sendable {
    case auto
    case required(String)
}

/// One turn of a conversation in a provider-neutral shape.
nonisolated enum Turn: Equatable, Sendable {
    case user(String)
    case assistant(text: String?, toolCalls: [ModelToolCall])
    /// Answers the immediately preceding assistant turn: one result per tool call, same ids, same order.
    case toolResults([ModelToolResult])
}

nonisolated struct ModelToolCall: Equatable, Sendable {
    let id: String
    let name: String
    let input: JSONValue
}

nonisolated struct ModelToolResult: Equatable, Sendable {
    let callID: String
    let json: String
    let isError: Bool
}

nonisolated struct ToolSpec: Equatable, Sendable {
    let name: String
    let description: String
    let inputSchema: JSONValue
}

nonisolated enum StopReason: Equatable, Sendable {
    case endTurn
    case toolUse
    case maxTokens
    case other(String)
}

nonisolated struct ModelReply: Equatable, Sendable {
    var text: String?
    var toolCalls: [ModelToolCall]
    var stop: StopReason
}

nonisolated enum TransportError: Error, Equatable, Sendable {
    case notConfigured
    case rateLimited(retryAfter: Duration?)
    case rejected(status: Int, message: String?)
    case unreachable(String)
    case timedOut
    case malformedReply(String)
}
