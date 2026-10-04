# IronPath/

## Files

| File | What | When to read |
| ---- | ---- | ------------ |
| `IronPathApp.swift` | App entry point, environment injection, legacy migration and watch sync on launch | Modifying app startup, adding environment objects |
| `ContentView.swift` | Root view, onboarding vs main app routing | Changing app navigation structure |
| `IronPath.entitlements` | App capabilities (iCloud/CloudKit, HealthKit) | Adding new entitlements |
| `Info.plist` | Keys not expressible as build settings (remote-notification background mode for CloudKit pushes) | Adding background modes or custom plist keys |

## Subdirectories

| Directory | What | When to read |
| --------- | ---- | ------------ |
| `Models/` | Data models (Workout, Exercise, UserProfile) | Adding/modifying domain types |
| `Training/` | Deterministic training engine: volume landmarks, splits, exercise selection, mesocycles, progression | Changing how plans and workouts are generated |
| `Persistence/` | SwiftData document store with per-record CloudKit sync, legacy migration, data reset | Storage, sync, migration issues |
| `ViewModels/` | @Observable ViewModels for views | Adding business logic, state management |
| `Views/` | SwiftUI views organized by feature | Building UI, modifying screens |
| `Services/` | Managers built on the document store, timers, HealthKit, import | Data operations, timers, integrations |
| `Protocols/` | DI protocols (DataManagerProtocols.swift) | Adding new service protocols |
| `Data/` | Static data (ExerciseDatabase) | Modifying built-in exercises |
| `Utilities/` | Logging, weight parsing/formatting, environment flags, UI test seeding | Debugging, adding utilities |
| `Assets.xcassets/` | App icons, colors, images | Modifying visual assets |
