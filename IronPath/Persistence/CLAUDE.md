# Persistence/

## Files

| File | What | When to read |
| ---- | ---- | ------------ |
| `StoredDocument.swift` | SwiftData model: one JSON-encoded domain value per record, by kind | Adding a new persisted type |
| `DocumentStore.swift` | Typed read/write over `StoredDocument` with tolerant decoding | Reading/writing persisted values |
| `PersistenceController.swift` | Builds the container; CloudKit sync when available, in-memory for tests | Sync setup, container configuration |
| `LegacyDataMigrator.swift` | One-time import from UserDefaults, iCloud KV store, and old CloudKit blobs | Migration from pre-SwiftData builds |
| `AppDataReset.swift` | Clear All Data across store, preferences, and synced devices | Data reset behavior |
| `CloudKitSchemaInitializer.swift` | Debug-only `-initializeCloudKitSchema` launch path that pushes the model's record types to the CloudKit development environment | Changing the model before a release |
