# Models/

## Files

| File | What | When to read |
| ---- | ---- | ------------ |
| `Workout.swift` | Workout, WorkoutExercise, ExerciseSet, SetType | Modifying workout structure, set types |
| `Exercise.swift` | Exercise, MuscleGroup, Equipment enums | Adding exercise types, muscle groups |
| `UserProfile.swift` | UserProfile, WorkoutPreferences, FitnessGoal | Modifying user settings, preferences |
| `GymProfile.swift` | GymProfile value, ExerciseEquipment (per-exercise overrides), equipment availability | Equipment config fields, standard plate and dumbbell sets |
| `GymProfiles.swift` | GymProfiles (all profiles, the active one, edits), GymProfileStorage seam, InMemoryGymProfileStorage | Multi-gym support, saving or loading gym profiles, tests that need profiles |
| `WorkoutHistory.swift` | WorkoutHistory (saved workouts, sessions, suggested weight, personal records, statistics), WorkoutHistoryStorage seam, InMemoryWorkoutHistoryStorage | Saving or querying workouts, personal records, tests that need history |
| `WorkoutHistoryExport.swift` | JSON and CSV export of Workout History | Export format changes |
| `WeightUnit.swift` | WeightUnit enum and the conversion factors | Unit conversion |
| `ExerciseGroup.swift` | Supersets, circuits, giant sets grouping | Implementing grouped exercises |
| `SetLogging.swift` | Set Logging: `log` (pure: set completion, un-completion, rest and superset follow-ups) and `carryOut` (timers); per-set-type rules | Completing or un-completing a set, rest timer starts, superset moves, historical entry completion |
| `AdvancedSetTypes.swift` | Drop sets, rest-pause, warmup set configs | Adding advanced set features |
| `EquipmentLoad/` | Equipment Load: loadable weights, plate breakdowns, weight show/read (`EquipmentLoad.swift`, loading rules in `LoadingRules.swift`, text-field edit rules in `WeightFieldModel.swift`) | Rounding to loadable weights, plate math, unit in effect, Gym Profile unit change |
| `EquipmentLoad/KettlebellListEditor.swift` | Validation for editing a profile's kettlebell list | Kettlebell editor rules |
| `CableMachineConfig.swift` | Cable machine weight stack settings | Cable calculator, equipment config |
| `CustomEquipment.swift` | User-defined equipment types | Custom equipment feature |
| `ExercisePreference.swift` | Per-exercise user preferences | Exercise customization |
| `ExerciseSimilarity.swift` | Exercise similarity scoring model | Exercise replacement logic |
| `MovementPattern.swift` | Movement pattern classifications | Exercise categorization |
| `WorkoutType.swift` | Workout type definitions | Workout categorization |
| `ImportSession.swift` | Workout import session state | Import feature |
| `ParsedWorkout.swift` | Parsed workout from import | Import feature |
