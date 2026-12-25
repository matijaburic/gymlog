# GymLog roadmap

See the [project context](PROJECT_CONTEXT.md) for requirements and approved
decisions and the [development guidelines](../AGENTS.md) for the ongoing process.
Track individual tasks in [GitHub Issues](https://github.com/matijaburic/gymlog/issues).

Phase 2 is the latest merged development phase. Phase 3 implementation for
[issue #5](https://github.com/matijaburic/gymlog/issues/5) is in progress on the recovered test branch, pending the owner-requested compact
workout entry revision, independent review and owner approval to merge.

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

## Phase 3 in progress

- Local workout drafts, per-set editing, completed history and prefill use
  transactional Android and web storage.
- The owner requested a compact exercise row with one shared weight field and
  four repetition inputs; empty boxes do not count as sets. Preserve detailed
  per-set editing and all existing measurements. This revision is pending.
- Independent review should cover persistence, atomic finish, stale browser
  tabs and Android signing configuration.
- Synthetic data only until the documented recovery test and Android signed
  upgrade rehearsal pass. The owner controls the persistent signing key and
  approves any clean test-device installation after a certificate mismatch.

## Recommended next task: Phase 4 — synchronization and durable signing

Add account-scoped synchronization of completed workouts over the verified
local store. Start with Firebase Spark if feasible, an owner-approved account
and region, and deny-by-default Firestore rules. Upload idempotently by stable
session ID and keep local records until the server confirms the write. Verify
recovery using synthetic workouts on a fresh Android installation and browser
profile. The real-data gate requires this verified recovery path, or a separately
approved and restore-tested private export, plus the signed Android upgrade
rehearsal.

## Phase 5 — historical workout import (planned)

After the recovery and signed-upgrade gates pass, prepare a private, validated
import of historical workouts, preserving dates, exercise IDs, ordered sets
and missing versus zero measurements. Never commit personal data. Verify
imported history and latest-session prefill before real-data use.

## Long-term direction (owner-approved vision, not implementation commitments)

GymLog should become a simple, professional workout management platform for
personal trainers and clients while retaining a fast standalone workout
experience. Prioritize minimal taps, progressive disclosure, mobile-first
responsive UI, and reliable data persistence and synchronization.

Future capabilities, to scope and sequence in separate issues after the
foundations are verified:

- Trainer and client roles; scoped client management and consent-based
  trainer-client relationships.
- Reusable workout programs, assigned workouts and completion tracking.
- Progress monitoring and trainer feedback.
- Eventual subscription-based monetization, only after product and business
  decisions are approved.

Evaluate data ownership, access control, user relationships and scalability
against the [long-term product vision](PROJECT_CONTEXT.md#long-term-product-vision-owner-approved-2026-12-25)
before extending the architecture. Do not implement future features early.

## Other planned or deferred work

- Custom exercise creation and persistence.
- Completed workout editing and progress analytics.
- Offline PWA startup.
