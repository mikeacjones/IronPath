import Foundation

// MARK: - Wire format seam

/// How one provider's HTTP API spells a `ModelRequest` and its reply. Both translations
/// are pure functions of their input, so they are tested without a network.
nonisolated protocol WireFormat: Sendable {
    var endpoint: URL { get }
    func headers(apiKey: String) -> [String: String]
    func body(for request: ModelRequest) throws -> Data
    func reply(from data: Data) throws -> ModelReply
    /// The provider's human-readable message from an error response body, if it has one.
    func errorMessage(from data: Data) -> String?
}

// MARK: - Shared helpers

private nonisolated func serialize(_ object: [String: Any]) throws -> Data {
    try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
}

private nonisolated func parseObject(_ data: Data) throws -> [String: Any] {
    guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        throw TransportError.malformedReply("Response is not a JSON object")
    }
    return object
}

private nonisolated func providerErrorMessage(from data: Data) -> String? {
    guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let error = object["error"] as? [String: Any] else {
        return nil
    }
    return error["message"] as? String
}

private nonisolated func foundationDictionary(_ value: JSONValue) -> [String: Any] {
    value.foundationObject as? [String: Any] ?? [:]
}

// MARK: - Anthropic

/// Anthropic `POST /v1/messages`.
nonisolated struct AnthropicWireFormat: WireFormat {
    var endpoint: URL { URL(string: "https://api.anthropic.com/v1/messages")! }

    func headers(apiKey: String) -> [String: String] {
        [
            "Content-Type": "application/json",
            "x-api-key": apiKey,
            "anthropic-version": "2023-06-01"
        ]
    }

    func body(for request: ModelRequest) throws -> Data {
        var body: [String: Any] = [
            "model": request.model,
            "max_tokens": request.maxOutputTokens,
            "system": request.system,
            "messages": messages(for: request.turns)
        ]

        if !request.tools.isEmpty {
            body["tools"] = request.tools.map { tool -> [String: Any] in
                [
                    "name": tool.name,
                    "description": tool.description,
                    "input_schema": foundationDictionary(tool.inputSchema)
                ]
            }
        }

        if case .required(let name) = request.toolChoice {
            body["tool_choice"] = ["type": "tool", "name": name]
        }

        return try serialize(body)
    }

    /// Anthropic wants alternating roles, and tool results are `user` content blocks. A user
    /// turn that follows tool results is therefore merged into the same message, after the
    /// results, which the API requires.
    private func messages(for turns: [Turn]) -> [[String: Any]] {
        var merged: [(role: String, blocks: [[String: Any]])] = []

        func append(role: String, blocks: [[String: Any]]) {
            if let last = merged.last, last.role == role {
                merged[merged.count - 1].blocks += blocks
            } else {
                merged.append((role, blocks))
            }
        }

        for turn in turns {
            switch turn {
            case .user(let text):
                append(role: "user", blocks: [["type": "text", "text": text]])

            case .assistant(let text, let toolCalls):
                var blocks: [[String: Any]] = []
                if let text, !text.isEmpty {
                    blocks.append(["type": "text", "text": text])
                }
                for call in toolCalls {
                    blocks.append([
                        "type": "tool_use",
                        "id": call.id,
                        "name": call.name,
                        "input": foundationDictionary(call.input)
                    ])
                }
                append(role: "assistant", blocks: blocks)

            case .toolResults(let results):
                let blocks = results.map { result -> [String: Any] in
                    var block: [String: Any] = [
                        "type": "tool_result",
                        "tool_use_id": result.callID,
                        "content": result.json
                    ]
                    if result.isError {
                        block["is_error"] = true
                    }
                    return block
                }
                append(role: "user", blocks: blocks)
            }
        }

        return merged.map { message -> [String: Any] in
            if message.blocks.count == 1,
               message.blocks[0]["type"] as? String == "text",
               let text = message.blocks[0]["text"] as? String {
                return ["role": message.role, "content": text]
            }
            return ["role": message.role, "content": message.blocks]
        }
    }

    func reply(from data: Data) throws -> ModelReply {
        let object = try parseObject(data)
        guard let content = object["content"] as? [[String: Any]] else {
            throw TransportError.malformedReply("Missing content array in response")
        }

        var texts: [String] = []
        var toolCalls: [ModelToolCall] = []

        for block in content {
            switch block["type"] as? String {
            case "text":
                if let text = block["text"] as? String {
                    texts.append(text)
                }
            case "tool_use":
                guard let id = block["id"] as? String,
                      let name = block["name"] as? String,
                      let input = block["input"] as? [String: Any],
                      let inputValue = JSONValue(foundation: input) else {
                    throw TransportError.malformedReply("Malformed tool_use block")
                }
                toolCalls.append(ModelToolCall(id: id, name: name, input: inputValue))
            default:
                continue
            }
        }

        let stop: StopReason
        switch object["stop_reason"] as? String {
        case "end_turn", "stop_sequence": stop = .endTurn
        case "tool_use": stop = .toolUse
        case "max_tokens": stop = .maxTokens
        case let other?: stop = .other(other)
        case nil: stop = toolCalls.isEmpty ? .endTurn : .toolUse
        }

        return ModelReply(
            text: texts.isEmpty ? nil : texts.joined(separator: "\n"),
            toolCalls: toolCalls,
            stop: stop
        )
    }

    func errorMessage(from data: Data) -> String? {
        providerErrorMessage(from: data)
    }
}

// MARK: - OpenAI

/// OpenAI `POST /v1/chat/completions`.
nonisolated struct OpenAIWireFormat: WireFormat {
    var endpoint: URL { URL(string: "https://api.openai.com/v1/chat/completions")! }

    func headers(apiKey: String) -> [String: String] {
        [
            "Content-Type": "application/json",
            "Authorization": "Bearer \(apiKey)"
        ]
    }

    func body(for request: ModelRequest) throws -> Data {
        var messages: [[String: Any]] = [["role": "system", "content": request.system]]

        for turn in request.turns {
            switch turn {
            case .user(let text):
                messages.append(["role": "user", "content": text])

            case .assistant(let text, let toolCalls):
                var message: [String: Any] = ["role": "assistant"]
                if let text, !text.isEmpty {
                    message["content"] = text
                }
                if !toolCalls.isEmpty {
                    // `arguments` is a JSON document inside a JSON string.
                    message["tool_calls"] = toolCalls.map { call -> [String: Any] in
                        [
                            "id": call.id,
                            "type": "function",
                            "function": ["name": call.name, "arguments": call.input.jsonText]
                        ]
                    }
                }
                messages.append(message)

            case .toolResults(let results):
                // One `tool` message per result; there is no per-result error flag.
                for result in results {
                    messages.append([
                        "role": "tool",
                        "tool_call_id": result.callID,
                        "content": result.json
                    ])
                }
            }
        }

        var body: [String: Any] = [
            "model": request.model,
            "messages": messages,
            "max_tokens": request.maxOutputTokens,
            "temperature": 0.7
        ]

        if !request.tools.isEmpty {
            body["tools"] = request.tools.map { tool -> [String: Any] in
                [
                    "type": "function",
                    "function": [
                        "name": tool.name,
                        "description": tool.description,
                        "parameters": foundationDictionary(tool.inputSchema)
                    ] as [String: Any]
                ]
            }
        }

        if case .required(let name) = request.toolChoice {
            body["tool_choice"] = ["type": "function", "function": ["name": name]]
        }

        return try serialize(body)
    }

    func reply(from data: Data) throws -> ModelReply {
        let object = try parseObject(data)
        guard let choices = object["choices"] as? [[String: Any]],
              let choice = choices.first,
              let message = choice["message"] as? [String: Any] else {
            throw TransportError.malformedReply("Missing choices[0].message in response")
        }

        var toolCalls: [ModelToolCall] = []
        for call in message["tool_calls"] as? [[String: Any]] ?? [] {
            guard let id = call["id"] as? String,
                  let function = call["function"] as? [String: Any],
                  let name = function["name"] as? String,
                  let arguments = function["arguments"] as? String else {
                throw TransportError.malformedReply("Malformed tool call")
            }

            // A tool with no parameters may come back with empty arguments.
            let argumentsText = arguments.trimmingCharacters(in: .whitespacesAndNewlines)
            let input: JSONValue
            if argumentsText.isEmpty {
                input = .object([:])
            } else if let parsed = JSONValue(jsonText: argumentsText), parsed.objectValue != nil {
                input = parsed
            } else {
                throw TransportError.malformedReply("Arguments for \(name) are not a JSON object")
            }
            toolCalls.append(ModelToolCall(id: id, name: name, input: input))
        }

        let text = message["content"] as? String

        let stop: StopReason
        switch choice["finish_reason"] as? String {
        case "stop": stop = .endTurn
        case "tool_calls", "function_call": stop = .toolUse
        case "length": stop = .maxTokens
        case let other?: stop = .other(other)
        case nil: stop = toolCalls.isEmpty ? .endTurn : .toolUse
        }

        return ModelReply(
            text: (text?.isEmpty ?? true) ? nil : text,
            toolCalls: toolCalls,
            stop: stop
        )
    }

    func errorMessage(from data: Data) -> String? {
        providerErrorMessage(from: data)
    }
}
