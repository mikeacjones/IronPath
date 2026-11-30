# Shared/

Compiled into both the iPhone app and the watch app (synchronized folder in both targets). Foundation only: no SwiftUI, HealthKit, or phone models.

## Files

| File | What | When to read |
| ---- | ---- | ------------ |
| `WatchSession.swift` | WatchConnectivity transfer types (`WatchContext`, `WatchSession`, exercises, sets, steps), message keys, and session logic: next step, logging, suggested values, rest after a step | Changing the phone/watch contract or in-workout logic |

## Notes

- A set has one step, or one step per drop / rest-pause mini-set. Step ids match the phone's set, drop entry or mini-set ids.
- Any change to these types must ship in both apps together. A persisted watch session that no longer decodes is dropped.
- Covered by `IronPathTests/Watch/` through the iPhone target.
