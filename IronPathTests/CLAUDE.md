# IronPathTests/

## Files

| File | What | When to read |
| ---- | ---- | ------------ |
| `EquipmentLoadTests.swift` | Loadable weights, breakdowns, plate changes and cross-unit behaviour (Swift Testing) | Changing rounding or the calculators |
| `ExerciseSetCompletionTests.swift` | Set completion rules per set type | Changing what counts as a completed set |
| `GymProfileUnitConversionTests.swift` | Gym profile lb/kg conversion | Changing unit handling in gym profiles |
| `ImportTests.swift` | CSV tokenizer, FitBod parsing, duplicate skipping | Changing import |
| `WeightConverterTests.swift` | Weight conversion, locale parsing, formatting | Changing weight parsing/formatting |
| `WorkoutVolumeTests.swift` | Volume totals (warm-ups and unfinished sets excluded) | Changing volume calculation |

## Subdirectories

| Directory | What | When to read |
| --------- | ---- | ------------ |
| `Helpers/` | Test data factories, in-memory stores | Creating test fixtures |
| `Mocks/` | Mock implementations of protocols | Adding mock services |
| `Persistence/` | Document store, legacy migration, store-backed managers, workout history | Testing storage and migration |
| `Training/` | Mesocycle planning, progression, plan manager, effort/volume, summaries | Testing the training engine |
| `ViewModels/` | ViewModel unit tests | Testing ViewModel logic |
| `Watch/` | Shared watch session logic, phone/watch mapping for every set type, watch sync context and result handling | Changing the watch companion |
