import XCTest
@testable import IronPath

final class WireFormatTests: XCTestCase {
    private let call = ModelToolCall(
        id: "call_1",
        name: "add_exercise",
        input: .object(["name": .string("Bench Press"), "sets": .int(3)])
    )

    private func request(toolChoice: ToolChoice = .auto) -> ModelRequest {
        ModelRequest(
            model: "test-model",
            apiKey: "secret",
            system: "You are a trainer.",
            turns: [
                .user("Build a workout"),
                .assistant(text: "On it", toolCalls: [call]),
                .toolResults([ModelToolResult(callID: "call_1", json: "{\"error\":\"nope\"}", isError: true)]),
                .user("Check your work")
            ],
            tools: [ToolSpec(
                name: "add_exercise",
                description: "Add one",
                inputSchema: .object(["type": .string("object")])
            )],
            toolChoice: toolChoice,
            maxOutputTokens: 1000,
            timeout: .seconds(30)
        )
    }

    private func json(_ data: Data) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    // MARK: - Anthropic

    func testAnthropicEncodesToolCallAndToolResultTurns() throws {
        let body = try json(AnthropicWireFormat().body(for: request()))

        XCTAssertEqual(body["model"] as? String, "test-model")
        XCTAssertEqual(body["max_tokens"] as? Int, 1000)
        XCTAssertEqual(body["system"] as? String, "You are a trainer.")
        XCTAssertNil(body["tool_choice"])

        let tools = try XCTUnwrap(body["tools"] as? [[String: Any]])
        XCTAssertEqual(tools.first?["name"] as? String, "add_exercise")
        XCTAssertEqual(tools.first?["description"] as? String, "Add one")
        XCTAssertNotNil(tools.first?["input_schema"] as? [String: Any])

        let messages = try XCTUnwrap(body["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.count, 3)

        XCTAssertEqual(messages[0]["role"] as? String, "user")
        XCTAssertEqual(messages[0]["content"] as? String, "Build a workout")

        XCTAssertEqual(messages[1]["role"] as? String, "assistant")
        let assistantBlocks = try XCTUnwrap(messages[1]["content"] as? [[String: Any]])
        XCTAssertEqual(assistantBlocks[0]["type"] as? String, "text")
        XCTAssertEqual(assistantBlocks[0]["text"] as? String, "On it")
        XCTAssertEqual(assistantBlocks[1]["type"] as? String, "tool_use")
        XCTAssertEqual(assistantBlocks[1]["id"] as? String, "call_1")
        XCTAssertEqual(assistantBlocks[1]["name"] as? String, "add_exercise")
        let input = try XCTUnwrap(assistantBlocks[1]["input"] as? [String: Any])
        XCTAssertEqual(input["name"] as? String, "Bench Press")
        XCTAssertEqual(input["sets"] as? Int, 3)

        // The tool results and the user turn that follows them share one user message,
        // results first.
        XCTAssertEqual(messages[2]["role"] as? String, "user")
        let userBlocks = try XCTUnwrap(messages[2]["content"] as? [[String: Any]])
        XCTAssertEqual(userBlocks.count, 2)
        XCTAssertEqual(userBlocks[0]["type"] as? String, "tool_result")
        XCTAssertEqual(userBlocks[0]["tool_use_id"] as? String, "call_1")
        XCTAssertEqual(userBlocks[0]["content"] as? String, "{\"error\":\"nope\"}")
        XCTAssertEqual(userBlocks[0]["is_error"] as? Bool, true)
        XCTAssertEqual(userBlocks[1]["type"] as? String, "text")
        XCTAssertEqual(userBlocks[1]["text"] as? String, "Check your work")
    }

    func testAnthropicEncodesRequiredToolChoice() throws {
        let body = try json(AnthropicWireFormat().body(for: request(toolChoice: .required("add_exercise"))))
        let choice = try XCTUnwrap(body["tool_choice"] as? [String: Any])
        XCTAssertEqual(choice["type"] as? String, "tool")
        XCTAssertEqual(choice["name"] as? String, "add_exercise")
    }

    func testAnthropicHeadersCarryKeyAndVersion() {
        let headers = AnthropicWireFormat().headers(apiKey: "secret")
        XCTAssertEqual(headers["x-api-key"], "secret")
        XCTAssertEqual(headers["anthropic-version"], "2023-06-01")
    }

    func testAnthropicDecodesToolCallReply() throws {
        let data = Data("""
        {
          "content": [
            {"type": "text", "text": "Let me look."},
            {"type": "tool_use", "id": "toolu_1", "name": "get_user_profile", "input": {}},
            {"type": "tool_use", "id": "toolu_2", "name": "add_exercise", "input": {"name": "Squat", "sets": 3}}
          ],
          "stop_reason": "tool_use"
        }
        """.utf8)

        let reply = try AnthropicWireFormat().reply(from: data)

        XCTAssertEqual(reply.text, "Let me look.")
        XCTAssertEqual(reply.stop, .toolUse)
        XCTAssertEqual(reply.toolCalls.map(\.id), ["toolu_1", "toolu_2"])
        XCTAssertEqual(reply.toolCalls[0].input, .object([:]))
        XCTAssertEqual(
            reply.toolCalls[1].input,
            .object(["name": .string("Squat"), "sets": .int(3)])
        )
    }

    func testAnthropicDecodesTextOnlyReply() throws {
        let data = Data(#"{"content":[{"type":"text","text":"VERIFIED"}],"stop_reason":"end_turn"}"#.utf8)
        let reply = try AnthropicWireFormat().reply(from: data)
        XCTAssertEqual(reply, ModelReply(text: "VERIFIED", toolCalls: [], stop: .endTurn))
    }

    func testAnthropicRejectsReplyWithoutContent() {
        XCTAssertThrowsError(try AnthropicWireFormat().reply(from: Data("{}".utf8))) { error in
            guard case TransportError.malformedReply = error else {
                return XCTFail("Expected malformedReply, got \(error)")
            }
        }
    }

    func testAnthropicExtractsErrorMessage() {
        let data = Data(#"{"error":{"type":"invalid_request_error","message":"bad model"}}"#.utf8)
        XCTAssertEqual(AnthropicWireFormat().errorMessage(from: data), "bad model")
    }

    // MARK: - OpenAI

    func testOpenAIEncodesToolCallAndToolResultTurns() throws {
        let body = try json(OpenAIWireFormat().body(for: request()))

        XCTAssertEqual(body["model"] as? String, "test-model")
        XCTAssertEqual(body["max_tokens"] as? Int, 1000)
        XCTAssertNil(body["tool_choice"])

        let tools = try XCTUnwrap(body["tools"] as? [[String: Any]])
        XCTAssertEqual(tools.first?["type"] as? String, "function")
        let function = try XCTUnwrap(tools.first?["function"] as? [String: Any])
        XCTAssertEqual(function["name"] as? String, "add_exercise")
        XCTAssertEqual(function["description"] as? String, "Add one")
        XCTAssertNotNil(function["parameters"] as? [String: Any])

        let messages = try XCTUnwrap(body["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.map { $0["role"] as? String }, ["system", "user", "assistant", "tool", "user"])
        XCTAssertEqual(messages[0]["content"] as? String, "You are a trainer.")
        XCTAssertEqual(messages[1]["content"] as? String, "Build a workout")

        XCTAssertEqual(messages[2]["content"] as? String, "On it")
        let toolCalls = try XCTUnwrap(messages[2]["tool_calls"] as? [[String: Any]])
        XCTAssertEqual(toolCalls.count, 1)
        XCTAssertEqual(toolCalls[0]["id"] as? String, "call_1")
        XCTAssertEqual(toolCalls[0]["type"] as? String, "function")
        let callFunction = try XCTUnwrap(toolCalls[0]["function"] as? [String: Any])
        XCTAssertEqual(callFunction["name"] as? String, "add_exercise")
        let arguments = try XCTUnwrap(callFunction["arguments"] as? String)
        XCTAssertEqual(JSONValue(jsonText: arguments), call.input)

        XCTAssertEqual(messages[3]["tool_call_id"] as? String, "call_1")
        XCTAssertEqual(messages[3]["content"] as? String, "{\"error\":\"nope\"}")
        XCTAssertEqual(messages[4]["content"] as? String, "Check your work")
    }

    func testOpenAIEncodesOneToolMessagePerResult() throws {
        var request = request()
        request.turns = [
            .user("go"),
            .assistant(text: nil, toolCalls: [
                ModelToolCall(id: "a", name: "x", input: .object([:])),
                ModelToolCall(id: "b", name: "y", input: .object([:]))
            ]),
            .toolResults([
                ModelToolResult(callID: "a", json: "{}", isError: false),
                ModelToolResult(callID: "b", json: "{}", isError: false)
            ])
        ]

        let body = try json(OpenAIWireFormat().body(for: request))
        let messages = try XCTUnwrap(body["messages"] as? [[String: Any]])

        XCTAssertEqual(messages.map { $0["role"] as? String }, ["system", "user", "assistant", "tool", "tool"])
        XCTAssertNil(messages[2]["content"])
        XCTAssertEqual(messages[3]["tool_call_id"] as? String, "a")
        XCTAssertEqual(messages[4]["tool_call_id"] as? String, "b")
    }

    func testOpenAIEncodesRequiredToolChoice() throws {
        let body = try json(OpenAIWireFormat().body(for: request(toolChoice: .required("add_exercise"))))
        let choice = try XCTUnwrap(body["tool_choice"] as? [String: Any])
        XCTAssertEqual(choice["type"] as? String, "function")
        let function = try XCTUnwrap(choice["function"] as? [String: Any])
        XCTAssertEqual(function["name"] as? String, "add_exercise")
    }

    func testOpenAIHeadersUseBearerToken() {
        XCTAssertEqual(OpenAIWireFormat().headers(apiKey: "secret")["Authorization"], "Bearer secret")
    }

    func testOpenAIDecodesToolCallReply() throws {
        let data = Data("""
        {
          "choices": [{
            "finish_reason": "tool_calls",
            "message": {
              "role": "assistant",
              "content": null,
              "tool_calls": [
                {"id": "call_a", "type": "function",
                 "function": {"name": "add_exercise", "arguments": "{\\"name\\":\\"Squat\\",\\"sets\\":3}"}},
                {"id": "call_b", "type": "function",
                 "function": {"name": "get_user_profile", "arguments": ""}}
              ]
            }
          }]
        }
        """.utf8)

        let reply = try OpenAIWireFormat().reply(from: data)

        XCTAssertNil(reply.text)
        XCTAssertEqual(reply.stop, .toolUse)
        XCTAssertEqual(reply.toolCalls.map(\.id), ["call_a", "call_b"])
        XCTAssertEqual(
            reply.toolCalls[0].input,
            .object(["name": .string("Squat"), "sets": .int(3)])
        )
        XCTAssertEqual(reply.toolCalls[1].input, .object([:]))
    }

    func testOpenAIDecodesTextOnlyReply() throws {
        let data = Data(#"{"choices":[{"finish_reason":"stop","message":{"role":"assistant","content":"VERIFIED"}}]}"#.utf8)
        let reply = try OpenAIWireFormat().reply(from: data)
        XCTAssertEqual(reply, ModelReply(text: "VERIFIED", toolCalls: [], stop: .endTurn))
    }

    func testOpenAIRejectsToolArgumentsThatAreNotJSON() {
        let data = Data("""
        {"choices":[{"finish_reason":"tool_calls","message":{"role":"assistant","tool_calls":[
          {"id":"c","type":"function","function":{"name":"add_exercise","arguments":"{not json"}}
        ]}}]}
        """.utf8)

        XCTAssertThrowsError(try OpenAIWireFormat().reply(from: data)) { error in
            guard case TransportError.malformedReply = error else {
                return XCTFail("Expected malformedReply, got \(error)")
            }
        }
    }

    func testOpenAIRejectsReplyWithoutChoices() {
        XCTAssertThrowsError(try OpenAIWireFormat().reply(from: Data(#"{"choices":[]}"#.utf8)))
    }

    // MARK: - Endpoint override

    func testBaseURLOverrideReplacesSchemeHostAndPortAndKeepsPath() throws {
        #if DEBUG
        let endpoint = AnthropicWireFormat().endpoint
        let overridden = HTTPModelTransport.endpoint(
            endpoint,
            overriddenBy: ["IRONPATH_AI_BASE_URL": "http://127.0.0.1:8765"]
        )
        XCTAssertEqual(overridden.absoluteString, "http://127.0.0.1:8765/v1/messages")

        let openAI = HTTPModelTransport.endpoint(
            OpenAIWireFormat().endpoint,
            overriddenBy: ["IRONPATH_AI_BASE_URL": "http://127.0.0.1:8765"]
        )
        XCTAssertEqual(openAI.absoluteString, "http://127.0.0.1:8765/v1/chat/completions")

        XCTAssertEqual(HTTPModelTransport.endpoint(endpoint, overriddenBy: [:]), endpoint)
        XCTAssertEqual(
            HTTPModelTransport.endpoint(endpoint, overriddenBy: ["IRONPATH_AI_BASE_URL": "not a url"]),
            endpoint
        )
        #else
        throw XCTSkip("The base URL override exists only in DEBUG builds")
        #endif
    }
}
