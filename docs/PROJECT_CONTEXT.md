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

The following requirements and implementation details come from the open
[Phase 2 pull request](https://github.com/matijaburic/gymlog/pull/2).

- Keep all 50 approved exercise names exactly as specified in the
  [catalog source](https://github.com/matijaburic/gymlog/blob/ac35e3a0e75a0ca7b7f00fafb5a6d8efd1ed3d2b/lib/features/workout/exercise_catalog.dart).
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
  The proposed model exposes exercise IDs, completion status and completion
  time for a future user-scoped query. Keep every set in its original order
  for future prefilling.
