# GymLog project context

GymLog is a personal gym workout tracker and progress analytics app for Android
and web. See the [development guidelines](../AGENTS.md) for repository rules and
the [roadmap](ROADMAP.md) for delivery status.

## Phase 1 foundation

The approved APK design uses a mobile-first Material 3 layout that also adapts to
desktop widths on web. The five bottom navigation destinations are Početna,
Trening, Napredak, Povijest and Profil. The interface uses Croatian, including
accessibility labels and tooltips. Source, comments and documentation use English.

Dark mode is the default. Profil provides a light/dark theme control, with the
preference saved locally when storage is available. Screens show empty states
until actual data is available. Example workouts and fabricated metrics are
excluded.

- Flutter stable, Android application ID `com.matijaburic.gymlog` and app
  version `0.1.0+1`. The [README](../README.md) documents setup and builds.
- Feature-based modules live in `lib/features/`. `lib/app/` owns themes, the
  responsive shell and GoRouter navigation. `lib/main.dart` loads preferences
  and starts the Riverpod provider scope. `lib/shared/` holds reusable
  presentation components.
- `lib/core/backend.dart` exposes injectable session and profile interfaces
  for future Firebase Authentication and Cloud Firestore adapters. Default
  implementations make no network calls. Profile access is scoped to the
  authenticated user ID. No Firebase project has been provisioned.
- Android APK and Web builds use separate manual workflows. The testing APK
  uses debug signing. Production signing is deferred. The web build is an
  installable PWA. Offline startup is pending.

## Phase 2 exercise catalog and workout models

The following requirements and implementation details were merged in
[PR #2](https://github.com/matijaburic/gymlog/pull/2).

- Keep all 50 approved exercise names exactly as specified in the
  [catalog source](../lib/features/workout/exercise_catalog.dart).
  Preserve stable IDs and retain similar exercises as separate entries.
  Sort alphabetically using Croatian ordering. Search ignores case and
  diacritics. Filter by primary muscle group and exercise type.
- Open a searchable multi-select picker from Trening. Show confirmed selections
  on the workout screen and retain them in memory while navigating. Prepare
  custom exercise support through a catalog provider.
- Use Firestore-compatible maps for exercises, workout sessions, workout
  exercises and ordered sets. Preserve exercise names with session entries.
  Support session and exercise notes.
- Preserve missing measurements as null and recorded zero values as zero.
  Support decimal kilograms, repetitions, external weight, bodyweight,
  assistance and resistance bands. Support duration, distance and speed,
  with optional average heart rate and energy expenditure.
- Prepare retrieval of the latest completed session for a given exercise.
  The model exposes exercise IDs, completion status and completion
  time for a future user-scoped query. Keep every set in its original order
  for future prefilling.

## Phase 3 local workout storage

The owner delegated the storage sequence decision to the coordinator and
planning task. [Issue #5](https://github.com/matijaburic/gymlog/issues/5)
records the agreed sequence. Phase 3 implements local-first logging and
history. Verified account-scoped recovery follows before real-data use.
Firebase provisioning, signing key placement and merging all require separate
owner approval.

- The injectable workout repository lives under `lib/features/workout/`.
  The Riverpod draft provider keeps its write queue alive across navigation.
  New edits are queued as they are entered. Structural changes are saved
  promptly. While a write is in flight, newer edits can be coalesced into
  the next write. A storage error retains pending edits in the running app.
  Lifecycle notifications are best-effort, so a process can exit before
  a pending write commits. The previous transaction remains recoverable.
  [Flutter lifecycle](https://api.flutter.dev/flutter/dart-ui/AppLifecycleState.html).
- Storage version 1 uses Android SQLite in `noBackupFilesDir/workouts.db`
  and the browser IndexedDB database `gymlog-workouts`. Android keeps the
  database and sidecars in the excluded app-private directory. The stores
  contain one draft slot with an increasing revision, nullable session ID
  and nullable JSON draft payload, plus completed records keyed by session ID.
  The payload contains the existing Firestore-compatible session map and
  draft-only raw editor inputs keyed by set ID. Session maps keep UTC epoch
  milliseconds, ordered exercises and sets, and saved exercise names.
  [Android Auto Backup](https://developer.android.com/identity/data/autobackup).
- Each mutation compares the expected active session ID and revision inside
  the storage transaction. Finish validates a committed revision and inserts
  the completed record while clearing the same matching draft in one
  transaction. A competing transaction invalidates the revision. Browser
  transactions request strict durability and report a failure if unavailable.
  The browser's origin and profile determine the store and its retention.
  [IndexedDB transactions](https://developer.mozilla.org/en-US/docs/Web/API/IndexedDB_API/Using_IndexedDB).
- Phase 2 had no stored workouts. The theme remains in the existing preferences
  entry. Later schema changes require a versioned, transactional migration with
  synthetic fixtures. An unsupported version or failed open or migration is
  surfaced as a storage error. Preserve the existing files or object stores
  and test migrations before increasing the schema version.
- History sorts by completion time and stable ID, both descending. Prefill
  looks up the newest matching completed session, copies ordered sets under
  new IDs, and leaves original notes with their source session. Draft editing
  covers weight and repetitions and retains the other Phase 2 measurements.
