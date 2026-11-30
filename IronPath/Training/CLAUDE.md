# Training/

Deterministic plan and workout generation following Renaissance Periodization's hypertrophy model.

## Files

| File | What | When to read |
| ---- | ---- | ------------ |
| `VolumeLandmarks.swift` | Weekly MV/MEV/MAV/MRV per muscle, start/peak volume by experience | Changing volume targets |
| `SplitTemplates.swift` | Weekly splits by days per week (full body, upper/lower, push/pull/legs, body part) | Changing which muscles each day trains |
| `ExerciseSelector.swift` | SFR-based exercise scoring against available equipment | Changing exercise choice |
| `RepScheme.swift` | Rep range and rest by training style and exercise type | Changing rep ranges or rest |
| `MesocyclePlanner.swift` | Sets per muscle per week (MEV toward MAV), RIR schedule, deload, time-budget fitting | Changing volume ramp or session length limits |
| `TrainingPlan.swift` | Plan configuration, planned session/exercise types, session-length volume cap note | Changing plan data shape |
| `ProgressionEngine.swift` | Double progression, deload loads, `FatigueMonitor` (regression holds volume or triggers early deload) | Changing load/rep targets between sessions |
| `WorkoutBuilder.swift` | Planned exercises to a startable `Workout` with warm-ups and techniques | Changing generated workout contents |
| `TrainingPlanManager.swift` | Owns the active mesocycle, advances sessions/weeks, deloads | Plan lifecycle, today's session |
| `WorkoutInsights.swift` | Calorie estimates, post-workout summaries, unlogged-work trimming | Changing summaries or early-finish handling |
