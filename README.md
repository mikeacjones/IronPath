# IronPath

An iOS and Apple Watch strength training app that builds hypertrophy programs from evidence-based rules, then tracks every set and adjusts the next session from what you actually lifted.

Plans follow Renaissance Periodization's [hypertrophy training model](https://rpstrength.com/blogs/articles/complete-hypertrophy-training-guide): volume landmarks, mesocycles with rising effort, and scheduled deloads. Everything is computed on device; there is no AI service or API key.

## Features

### Training Plans
- **Mesocycles** of 3 to 6 hard weeks (4 by default) followed by a deload week; effort ramps from 3 reps in reserve (RIR) down to 0
- **Volume landmarks** per muscle (MV, MEV, MAV, MRV): weekly sets start near your minimum effective volume and climb toward your maximum adaptive volume, never past your maximum recoverable volume
- **Splits** for 2 to 6 days a week (full body, upper/lower, push/pull/legs). Full body rotates smaller muscles so each session fits the time budget
- **Session length limits**: sets are trimmed to fit your available time (about 20 working sets in 60 minutes), cutting excess volume first and smaller muscles before larger ones. Onboarding and plan setup show what each length fits and which muscles would be held back
- **Exercise selection** by stimulus-to-fatigue ratio, using only the equipment in your active gym (bench movements need a bench; custom exercises can be marked "Needs a bench")
- **Double progression**: add reps within the range until every set hits the top, then add the smallest available load
- **Fatigue monitoring**: muscles whose performance regresses hold their volume, and widespread regression prompts an early deload
- Plan overview with the weekly schedule, effort by week, and each muscle's volume against its landmarks

### Workout Tracking
- **Today's session** from your plan, or a **Quick Workout** by focus and time
- Prescribed load and reps for each exercise, with the reason (for example "Hit 12+ reps on every set. Load goes up.")
- **Advanced techniques**: drop sets, rest-pause, warm-up sets, timed sets
- **Supersets and circuits** with automatic rotation and shared rest
- Rest timer with background notifications
- Exercise swaps ranked by similarity
- Finish early: only logged work is saved, and unlogged exercises keep their targets
- Post-workout summary with personal records (weight, reps, volume)
- In-progress workouts survive app restarts

### Apple Watch
- Today's planned session on the wrist, with each set's target
- Log weight and reps with the Digital Crown; drop sets, rest-pause and timed sets log step by step
- Rest timer with a haptic when rest is over, plus +15s and skip
- HealthKit strength workout with live heart rate and calories, saved to Health when you finish
- Finish early or discard; finished workouts appear in the iPhone history and advance the plan
- Plan setup, history and imports stay on the iPhone

### Gym Profiles
- Multiple gyms (home, commercial, hotel) with their own equipment
- Cable machine weight calculator with pin positions
- Plate calculator for barbell exercises
- Dumbbell ranges and weight increments

### Exercise Library
- 170+ built-in exercises, searchable by name, alternate name, muscle, or equipment
- Video links for form reference
- Custom exercises and custom equipment

### History and Progress
- Calendar history; add or edit past workouts
- Weekly volume chart and personal records board
- Import from FitBod CSV (duplicates are skipped)
- Export to JSON or CSV

### Sync and Integration
- **iCloud sync** per record through SwiftData and CloudKit (workouts, plans, gyms, preferences)
- **Apple Health**: completed workouts are saved to Health. The iPhone only writes; the watch also reads heart rate and active energy during a workout

## Requirements

- iOS 26.1+
- watchOS 26+ for the watch app
- Xcode 27

## Getting Started

1. Clone the repository
2. Open `IronPath.xcodeproj` in Xcode
3. Build and run on a device or simulator
4. Complete onboarding; it creates your first mesocycle
5. Start today's session from the Workout tab

### CloudKit

Records sync through the `iCloud.com.kotrs.IronPath` container. Release builds use the production environment, which only has record types that were deployed from development. Before shipping a build that changes the SwiftData model (or the first SwiftData build):

1. Run a Debug build with the `-initializeCloudKitSchema` launch argument on a device or simulator signed in to iCloud. It writes every record type and field to the development environment using a throwaway store; check the console for `CloudKit schema: development environment initialized`.
2. Create a management token in CloudKit Console > Settings > Tokens & Keys, then run `xcrun cktool save-token --type management` once.
3. Run `scripts/cloudkit-schema.sh` to see what production is missing.
4. In CloudKit Console, open the container's schema and choose Deploy Schema Changes.
5. Run `scripts/cloudkit-schema.sh` again; it exits 0 when production matches development.

Remote-notification background mode (`Info.plist`) and the `aps-environment` entitlement let CloudKit push changes from other devices. Xcode switches `aps-environment` to production when archiving.

### Testing

Unit tests run against in-memory stores and never touch your data. For simulator testing, these launch arguments start the app with an in-memory store:

| Argument | Effect |
| -------- | ------ |
| `-uiTesting` | In-memory store, no CloudKit |
| `-seedOnboarded` | Skips onboarding with a default profile, gym, and plan |
| `-seedHistory` | Logs the plan's first week so progression is visible |

To try the watch app, run the `IronPath` scheme on an iPhone simulator that has a paired Apple Watch simulator (`xcrun simctl list pairs`), then run the `IronPathWatch` scheme on that watch. The phone publishes today's session as soon as it sees the watch app installed.

### App Icon

The icon is drawn in code: four plates that grow and warm in color along a barbell, one per building week of a mesocycle. `swift scripts/render-app-icon.swift` regenerates the standard, dark, and tinted variants in `AppIcon.appiconset`. The watch app uses a copy of the standard variant.

## Architecture

MVVM with protocol-based dependency injection (`DependencyContainer`).

```
IronPath/
├── Training/       # Deterministic engine: landmarks, splits, selection, mesocycles, progression
├── Persistence/    # SwiftData document store, CloudKit sync, legacy migration
├── Models/         # Domain types (Workout, Exercise, UserProfile, GymProfile)
├── Services/       # Managers on the document store, timers, HealthKit, import
├── ViewModels/     # @Observable view models
├── Views/          # SwiftUI views by feature (Workout, Training, ActiveWorkout, History, Profile)
├── Protocols/      # Service protocols for testability
├── Data/           # Built-in exercise database
└── Utilities/      # Logging, weight parsing, environment flags, test seeding
IronPathWatch/      # watchOS app: session store, HealthKit tracker, Digital Crown logging
Shared/             # Phone/watch transfer types and session logic, compiled into both apps
```

The phone sends today's session to the watch through the WatchConnectivity application context, with its own `Workout` embedded as a compressed payload. The watch returns the finished session with `sendMessage` when the phone is reachable, falling back to the queued `transferUserInfo`; the phone rebuilds the workout from the payload and saves it, which advances the plan.

## Tech Stack

- **SwiftUI** with the Observation framework
- **SwiftData** with CloudKit sync
- **HealthKit** (workout sessions on the watch)
- **WatchConnectivity**
- **Swift Testing** and XCTest

## License

This project is proprietary software. All rights reserved.

---

## Roadmap

| Feature | Description | Status |
|---------|-------------|--------|
| Per-set RIR logging | Record actual reps in reserve to tune volume between weeks | Planned |
| Workout templates | Save and reuse custom workouts outside the plan | Planned |
| Muscle heatmap | Trained muscles over time | Planned |
| Strength standards | Compare lifts to population benchmarks | Planned |
| Apple Watch app | Log sets from the wrist | Shipped (v1) |
| Watch complications | Next session and rest time on the watch face | Planned |
| Widgets | Next session and weekly volume on the home screen | Planned |
| Strava/Garmin export | Send workouts to other platforms | Planned |
