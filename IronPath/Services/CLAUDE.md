# Services/

## Files

| File | What | When to read |
| ---- | ---- | ------------ |
| `DependencyContainer.swift` | Central DI container for all services | Adding new services, understanding DI |
| `RestTimerManager.swift` | Global rest timer with timerTick heartbeat | Rest timer functionality, timer UI |
| `ActiveWorkoutManager.swift` | In-progress workout state persistence | Workout session recovery |
| `PendingWorkoutManager.swift` | Generated workout before starting | Workout generation flow |
| `EquipmentManager.swift` | Equipment catalog (standard + custom) | Adding equipment types |
| `ExercisePreferenceManager.swift` | User exercise preferences | Exercise customization |
| `CustomEquipmentStore.swift` | Custom equipment persistence | Custom equipment CRUD |
| `CustomExerciseStore.swift` | Custom exercise persistence | Custom exercise CRUD |
| `ExerciseSimilarityService.swift` | Find similar exercises | Exercise replacement suggestions |
| `ExerciseSimilarityCalculator.swift` | Similarity scoring logic | Tuning similarity algorithm |
| `ExerciseTimerManager.swift` | Timed exercise countdown | Timed set functionality |
| `CloudSyncManager.swift` | iCloud sync | Sync issues, CloudKit |
| `WorkoutHistoryDocument.swift` | WorkoutHistoryDocument (workouts, deletions, clearedAt), WorkoutHistoryMerge (pure merge rules), WorkoutHistoryLocalStore (UserDefaults key and migration from the old array) | Changing what Workout History syncs, merge rules, local storage format |
| `WorkoutHistorySyncQueue.swift` | WorkoutHistoryRemote seam and the serial, coalescing fetch-merge-save queue with conflict retries | Upload or restore behaviour, CloudKit conflicts |
| `HealthKitManager.swift` | HealthKit integration | Health data, calorie tracking |
| `AppSettings.swift` | User app preferences | App-wide settings |

## Subdirectories

| Directory | What | When to read |
| --------- | ---- | ------------ |
| `AgentRun/` | Workout generation loop over a model transport (WorkoutAI) | Agent Run behavior, provider wire formats |
| `AIProviders/` | AI providers (Claude, OpenAI), agent tools and prompts | AI features, prompt engineering |
| `Import/` | Workout import from external sources | Import feature |
