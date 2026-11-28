# AgentRun/

## Files

| File | What | When to read |
| ---- | ---- | ------------ |
| `WorkoutAI.swift` | `WorkoutAI` (generateWorkout, isReady), `WorkoutRequest`, `WorkoutAIError`, `Environment` | Changing the Agent Run loop, refine pass, limits, error text |
| `WorkoutAI+SingleRequests.swift` | `replacement`, `customExercise`, `exercises(forEquipmentNamed:)`, `estimatedCalories`, `summary` and their reply parsers | Changing a one-request operation, calorie fallback, summary policy, reply parsing |
| `ModelTransport.swift` | Transport seam: `ModelTransport`, `ModelRequest`, `Turn`, `ModelReply`, `TransportError` | Adding a transport, changing the conversation shape |
| `WireFormat.swift` | `AnthropicWireFormat`, `OpenAIWireFormat`: pure request-body and reply translation | Provider JSON shape issues, adding a provider |
| `HTTPModelTransport.swift` | URLSession transport, logging, status mapping, DEBUG-only `IRONPATH_AI_BASE_URL` override | HTTP errors, pointing the simulator at a stand-in server |
| `JSONValue.swift` | Sendable JSON value used in turns and tool schemas | Converting tool input or schemas |
