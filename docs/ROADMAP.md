# GymLog roadmap

See the [project context](PROJECT_CONTEXT.md) for requirements and approved
decisions and the [development guidelines](../AGENTS.md) for the ongoing process.
Track individual tasks in [GitHub Issues](https://github.com/matijaburic/gymlog/issues).

Phase 2 is the latest merged development phase. Phase 3 implementation for
[issue #5](https://github.com/matijaburic/gymlog/issues/5) is pending independent
review and owner approval to merge.

## Merged on main

- **Phase 1 foundation.** The Croatian shell, responsive navigation, themes,
  empty states, injectable backend interfaces, installable PWA and independent
  manual APK and Web workflows were merged in
  [PR #1](https://github.com/matijaburic/gymlog/pull/1).
- **Android build.** The first Android APK workflow run on `main` succeeded.
  The testing APK uses debug signing.

- **Phase 2 exercise catalog and workout models.**
  [PR #2](https://github.com/matijaburic/gymlog/pull/2) merged the
  catalog, picker and serialization models. The
  PR records passing formatting, static analysis and all 16 Flutter tests,
  plus successful separate
  [Android](https://github.com/matijaburic/gymlog/actions/runs/51549716037) and
  [Web](https://github.com/matijaburic/gymlog/actions/runs/51549780074) builds.

## Development coordination

[PR #4](https://github.com/matijaburic/gymlog/pull/4) introduces the
version-controlled development protocol, project context and roadmap as tracked
in [issue #3](https://github.com/matijaburic/gymlog/issues/3). See the
[open pull requests](https://github.com/matijaburic/gymlog/pulls) for live review
status.

## Phase 3 pending review

- Local workout drafts, per-set editing, completed history and prefill use
  transactional Android and web storage.
- Independent review should cover persistence, atomic finish, stale browser
  tabs and Android signing configuration.
- Synthetic data only until the documented recovery test and Android signed
  upgrade rehearsal pass. The owner controls the persistent signing key and
  approves any clean test-device installation after a certificate mismatch.

## Recommended next task

Add account-scoped synchronization of completed workouts over the verified
local store. Start with Firebase Spark if feasible, an owner-approved account
and region, and deny-by-default Firestore rules. Upload idempotently by stable
session ID and keep local records until the server confirms the write. Verify
recovery using synthetic workouts on a fresh Android installation and browser
profile. The real-data gate requires this verified recovery path, or a separately
approved and restore-tested private export, plus the signed Android upgrade
rehearsal.

## Planned or deferred

- Custom exercise creation and persistence.
- Historical workout import, completed workout editing and progress analytics.
- Offline PWA startup.
