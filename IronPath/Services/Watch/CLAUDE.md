# Services/Watch/

Phone side of the Apple Watch companion. The transfer types live in `/Shared`.

## Files

| File | What | When to read |
| ---- | ---- | ------------ |
| `WatchSyncManager.swift` | WatchConnectivity session: picks today's session (active phone workout, queued workout, or next plan slot), publishes it as the application context, and saves finished watch workouts to history | Changing what the watch shows, or how watch results are saved |
| `WatchSessionMapper.swift` | `Workout` to `WatchSession` and back; maps logged steps onto standard, warm-up, drop, rest-pause and timed sets | Adding a set type, changing what the watch logs |

## Notes

- The phone's `Workout` JSON travels inside the session as an LZFSE-compressed payload. Results are rebuilt from it, so the phone keeps no state about what it sent.
- Results are trimmed to logged work and deduplicated by workout id. Plan progress advances on its own because `TrainingPlanManager` derives it from history.
- The watch saves the workout to Apple Health, so the phone does not.
- Started from `IronPathApp.init` except under unit tests. Tests drive `makeContext()` and `receiveResult(_:)` directly.
