# 0002: Store each value as its own synced record

- Status: accepted
- Date: 2026-11-30
- Supersedes: [0001](0001-merge-workout-history-by-id.md)
- Beads: IronPath-exh.4, IronPath-exh.12

## Context

Two lines of work solved the same problem, losing workouts when two devices
sync, in different ways. One kept Workout History as a single document and
merged it by id on every write (ADR 0001). The other moved all persistence to a
SwiftData store. On 2026-11-30 the owner chose the second line as the product,
so its storage design is the one in force and is recorded here.

## Decision

Every saved value is a Document: one `StoredDocument` record holding the value
as JSON, with a `kind`, the value's own id in `documentID`, a `sortDate` and a
`modifiedAt`. Workouts, Gym Profiles, the user profile, custom exercises and
equipment, exercise preferences and the Training Plan are all stored this way.

- **Sync** is SwiftData's CloudKit mirroring of those records. There is no
  upload queue and no merge function of our own.
- **No uniqueness.** CloudKit-backed SwiftData cannot enforce unique ids, so two
  records with one `documentID` can exist after a sync. `DocumentStore` removes
  duplicates on read: the newest `modifiedAt` is kept and the rest are deleted.
- **Reading is tolerant.** A record that fails to decode is skipped and left
  untouched, so a value written by a newer build is never overwritten.
- **No history cap.** Each workout is its own small record.
- **Legacy data** is imported once per install by `LegacyDataMigrator` and left
  in place as a backup. Imported records are stamped with the oldest possible
  `modifiedAt`, so a record written since always wins the duplicate rule
  (IronPath-exh.4).
- **Tests and UI tests** run on an in-memory container and a throwaway
  UserDefaults suite (`AppEnvironment.usesEphemeralStorage`).

## Consequences

- Two devices logging different workouts cannot overwrite each other, and a
  delete is a record delete that sync carries.
- Newest-wins applies per value. Two devices editing the same workout offline
  keep only the later edit.
- Deletions leave no trace. A legacy value deleted after migration is imported
  again on a new install, because the legacy data still contains it and nothing
  says it was deleted (IronPath-exh.12, undecided).
- A lifter who finishes onboarding on a new install before sync delivers their
  profile replaces it, by the same newest-wins rule (IronPath-exh.5, undecided).
- Sync behaviour cannot be exercised in the simulator without an iCloud
  account. The duplicate rule and the legacy import are tested against an
  in-memory store; real CloudKit timing is not.

## Rejected

- **One merged history document (ADR 0001).** It kept a 1 MB-bounded record and
  a hand-written merge with deletion entries. It handles deletions better than
  this design, but it covers only Workout History and every other value still
  needed its own sync.
