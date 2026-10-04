# IronPathWatch/

watchOS companion app (`com.kotrs.IronPath.watchkitapp`), embedded in the iPhone app. It runs today's planned session; plan setup, history and imports stay on the phone.

## Files

| File | What | When to read |
| ---- | ---- | ------------ |
| `IronPathWatchApp.swift` | Entry point; shows Home or the workout in progress | Changing app startup |
| `Info.plist` | `WKBackgroundModes` workout-processing (excluded from resources) | Adding background modes |
| `IronPathWatch.entitlements` | HealthKit | Adding capabilities |

## Subdirectories

| Directory | What | When to read |
| --------- | ---- | ------------ |
| `Services/` | `WatchWorkoutStore` (state, persistence, rest timer, finish), `WorkoutTracker` (HealthKit session, heart rate, calories), `PhoneConnector` (WatchConnectivity) | Workout logic, HealthKit, sync |
| `Views/` | Home, workout list with live metrics, set logging with the Digital Crown, rest countdown | Watch UI |
| `Assets.xcassets/` | Icon (same artwork as the phone) and accent color | Visual assets |

## Notes

- The in-progress session and latest context are stored in `UserDefaults`, and the HealthKit session is recovered on relaunch.
- Set logging uses one focusable tile row that owns the Digital Crown. Crown detents are counted at a fixed stride and multiplied by the selected value's step, because the crown modifier keeps its initial stride.
- Finishing sends the session back and saves the workout to Health. Discarding does neither. The result goes by `sendMessage` when the phone is reachable (wakes the iPhone app), otherwise by `transferUserInfo` (queued until the phone app runs). The phone drops results it has already saved, so a fallback after a failed send is safe.
- The watch simulator's `transferUserInfo` to the phone is unreliable (the phone daemon drops it), so simulator testing relies on the `sendMessage` path with both apps running.
- Shared types and session logic are in `/Shared`.
