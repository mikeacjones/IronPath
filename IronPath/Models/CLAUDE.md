# Models/

## Files

| File | What | When to read |
| ---- | ---- | ------------ |
| `Workout.swift` | Workout, WorkoutExercise, ExerciseSet, SetType | Modifying workout structure, set types |
| `Exercise.swift` | Exercise, MuscleGroup, Equipment enums | Adding exercise types, muscle groups |
| `UserProfile.swift` | UserProfile, WorkoutPreferences, FitnessGoal | Modifying user settings, preferences |
| `GymProfile.swift` | GymProfile, GymSettings, equipment availability | Multi-gym support, equipment config |
| `WeightUnit.swift` | WeightUnit enum, conversion helpers, formatWeight() | Weight display, unit conversion |
| `ExerciseGroup.swift` | Supersets, circuits, giant sets grouping | Implementing grouped exercises |
| `AdvancedSetTypes.swift` | Drop sets, rest-pause, warmup set configs | Adding advanced set features |
| `CableMachineConfig.swift` | Cable machine weight stack settings | Cable calculator, equipment config |
| `EquipmentLoad/` | `EquipmentLoad` and its `LoadingRule`s: which weights a gym's plates, stacks, dumbbells and kettlebells can make; `KettlebellListEditor` validates edits to the kettlebell list, how a weight is made up, in the unit a screen shows | Rounding a weight, plate or cable breakdowns, any place a workout's unit can differ from the gym's |
| `CustomEquipment.swift` | User-defined equipment types | Custom equipment feature |
| `ExercisePreference.swift` | Per-exercise user preferences | Exercise customization |
| `ExerciseSimilarity.swift` | Exercise similarity scoring model | Exercise replacement logic |
| `MovementPattern.swift` | Movement pattern classifications | Exercise categorization |
| `ImportSession.swift` | Workout import session state | Import feature |
| `LenientDecoding.swift` | Enums that decode unknown raw values to a fallback | Adding enums to persisted models |
| `ParsedWorkout.swift` | Parsed workout from import | Import feature |
