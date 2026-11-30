# Services/

## Files

| File | What | When to read |
| ---- | ---- | ------------ |
| `DependencyContainer.swift` | Central DI container for all services | Adding new services, understanding DI |
| `WorkoutDataManager.swift` | Workout history (one synced record per workout, cached reads), PR detection, export | Saving/loading workouts, history queries, PRs |
| `RestTimerManager.swift` | Global rest timer with timerTick heartbeat | Rest timer functionality, timer UI |
| `ActiveWorkoutManager.swift` | In-progress workout state persistence | Workout session recovery |
| `PendingWorkoutManager.swift` | Built workout that hasn't been started yet | Workout start flow |
| `EquipmentManager.swift` | Equipment catalog (standard + custom) | Adding equipment types |
| `ExercisePreferenceManager.swift` | User exercise preferences | Exercise customization |
| `CustomEquipmentStore.swift` | Custom equipment persistence | Custom equipment CRUD |
| `CustomExerciseStore.swift` | Custom exercise persistence | Custom exercise CRUD |
| `ExerciseSimilarityService.swift` | Find similar exercises | Exercise swap suggestions |
| `ExerciseSimilarityCalculator.swift` | Similarity scoring logic | Tuning similarity algorithm |
| `ExerciseTimerManager.swift` | Timed exercise countdown | Timed set functionality |
| `HealthKitManager.swift` | Write-only HealthKit workout export | Apple Health integration |
| `AppSettings.swift` | User app preferences | App-wide settings |

## Subdirectories

| Directory | What | When to read |
| --------- | ---- | ------------ |
| `Import/` | Workout import from external sources (FitBod CSV) | Import feature |
| `Watch/` | Apple Watch sync: publishes today's session, saves workouts finished on the watch | Watch companion behavior on the phone side |
