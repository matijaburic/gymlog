# GymLog roadmap

See the [project context](PROJECT_CONTEXT.md) for requirements and approved
decisions and the [development guidelines](../AGENTS.md) for the ongoing process.
Track individual tasks in [GitHub Issues](https://github.com/matijaburic/gymlog/issues).

The current development phase is Phase 2, which awaits owner approval.
Phase 1 is the latest merged phase.

## Merged on main

- **Phase 1 foundation.** The Croatian shell, responsive navigation, themes,
  empty states, injectable backend interfaces, installable PWA and independent
  manual APK and Web workflows were merged in
  [PR #1](https://github.com/matijaburic/gymlog/pull/1).
- **Android build.** The first Android APK workflow run on `main` succeeded.
  The testing APK uses debug signing.

## In review

- **Phase 2 exercise catalog and workout models.**
  [PR #2](https://github.com/matijaburic/gymlog/pull/2) is open and awaits
  owner approval. It adds the catalog, picker and serialization models. The
  PR records passing formatting, static analysis and all 16 Flutter tests,
  plus successful separate
  [Android](https://github.com/matijaburic/gymlog/actions/runs/51549716037) and
  [Web](https://github.com/matijaburic/gymlog/actions/runs/51549780074) builds.
- **Development coordination and documentation.**
  [Issue #3](https://github.com/matijaburic/gymlog/issues/3) tracks the
  version-controlled protocol, project context and roadmap.

## Recommended next task

Resolve the pending owner approval for Phase 2 through PR #2. After Phase 2
merges, prepare workout logging requirements using the approved catalog and
workout models. Offline startup and production signing remain open.

## Planned or deferred

- Workout logging, including future prefilling from the latest completed
  session for each exercise.
- Custom exercise creation and persistence.
- Historical workout import and progress analytics.
- Firebase Authentication and Cloud Firestore integration, including
  user-scoped access and data security rules before connecting real data.
- Production signing when needed and offline PWA startup as future work.
