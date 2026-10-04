# Utilities/

## Files

| File | What | When to read |
| ---- | ---- | ------------ |
| `AppLogger.swift` | OSLog-based logging | Adding logging, debugging |
| `WeightConverter.swift` | Weight unit conversion, locale-aware parsing and formatting | Unit conversion, weight text fields |
| `AppEnvironment.swift` | Process flags (tests, `-uiTesting`) that switch to ephemeral storage | Keeping tests off real data |
| `StableUUID.swift` | Name-based UUIDs identical on every device | IDs for built-in exercises and singleton records |
| `UITestSeeder.swift` | Seeds the in-memory store for `-seedOnboarded` / `-seedHistory` launches | UI and simulator end-to-end testing |
