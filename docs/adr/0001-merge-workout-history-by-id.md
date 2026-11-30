# 0001: Sync Workout History by merging workouts by id

- Status: superseded by [0002](0002-store-each-value-as-its-own-synced-record.md). This decision was made on the line of work that kept one history blob; the product continues from the line that stores one record per workout, where this merge does not exist.
- Date: 2026-11-28
- Beads: IronPath-1u8.13 (sync), IronPath-1u8.14 (history cap)

## Context

Workout History is one JSON array, kept in UserDefaults (`workout_history`) and
mirrored to one CloudKit record (`workout_history_v1`, field `data`). Sync was
whole-blob and newest-wins:

- On launch, if the CloudKit record's `updatedAt` was newer than the local copy,
  the local history was replaced. A workout logged offline on another device
  was lost.
- An upload that hit `serverRecordChanged` refetched the record and overwrote
  its data, dropping whatever another device had added in the meantime.
- After "clear all data" on one device, a second device found no record and
  pushed its own copy back.
- Each save started its own unordered upload task.

The history was also capped at 100 workouts, partly to stay under CloudKit's
1 MB limit for a record. A lifter training four times a week lost history after
about six months, and imports above 100 workouts were silently dropped.

`Workout` had no modification date, which limited conflict resolution.

## Decision

Keep one CloudKit record, but make every write a merge.

1. **What is stored.** A `WorkoutHistoryDocument`:
   `{ workouts: [Workout], deletions: [UUID: Date], clearedAt: Date? }`.
   `Workout` gains an optional `modifiedAt` that every update stamps. Old data
   decodes with `modifiedAt == nil`, read as `completedAt ?? createdAt`.
2. **Where it is stored.** Locally, the document lives in UserDefaults under a
   new key. The legacy `workout_history` array is still read on first launch and
   migrated. In CloudKit, the document goes in a `CKAsset` field (`document`)
   on the same record. Assets are not bound by the 1 MB record limit, so **the
   100-workout cap is removed**.
3. **Merge rule** (pure, in one function, unit tested):
   - The union of workouts by id. When both sides have an id, the later
     `modifiedAt` wins, and the local copy wins a tie.
   - A deletion entry removes the workout if `deletedAt >= modifiedAt`, so an
     edit made after a delete brings the workout back. The deletion maps are
     merged by keeping the later date.
   - `clearedAt` takes the later of the two. Any workout whose effective
     modification date is at or before it is dropped.
   - Deletion entries older than 400 days are pruned.
4. **Uploads** go through one serial queue that coalesces pending saves. Each
   upload fetches the server record, merges the server document into the
   local one, and saves with `ifServerRecordUnchanged`. On `serverRecordChanged`
   it merges again and retries, up to 3 times. The merged result is also
   written back locally.
5. **Restores** (launch and app foreground) fetch, merge into local, and
   upload only if the merge changed something the server lacks. Fetching on
   foreground replaces the "cold launch only" behaviour. A CloudKit
   subscription was not added because it needs push entitlements.
6. **Compatibility.** While the encoded workouts fit under 900 KB, the
   legacy `data` field is still written, so an older app build on another
   device keeps seeing workouts. A new build merges any legacy `data` it finds
   as one more source. Deletions made by an older build cannot be seen, and
   such workouts can come back. This is accepted.

## Consequences

- Workouts logged on two devices are no longer lost. Deletions and "clear all
  data" propagate.
- The stored shape changes (a new key and a new record field). Old local data
  is migrated on first read, and nothing is deleted until the migration has
  written the new key.
- Each `Workout` carries one more optional field.
- The merge lives behind the Workout History storage seam (IronPath-1u8.6), in
  the CloudKit adapter, and is tested as a pure function.

## Rejected

- **One CloudKit record per workout, with tombstone records.** This is the most
  robust option, but it is a larger migration, needs zone change tokens, and
  goes beyond what a single-user app needs.
- **Raising the cap to fit 1 MB.** This keeps a silent data loss, only later.
