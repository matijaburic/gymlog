# GymLog project context

GymLog is evolving from a personal gym workout tracker into an exceptionally
simple, intuitive and professional workout management platform for personal
trainers and their clients, on Android and responsive web. Individual users
must continue to have a first-class, uncomplicated experience. See the
[development guidelines](../AGENTS.md) for repository rules and the
[roadmap](ROADMAP.md) for delivery status.

## Long-term product vision (owner-approved, 2026-12-25)

Prioritize speed and simplicity over feature quantity. Minimize taps and
scrolling during workouts, and progressively disclose advanced functionality
only when it is needed. Keep the mobile-first experience responsive on web.
Reliable data persistence, synchronization and recovery are fundamental.
Do not impose trainer-specific workflows or unnecessary complexity on
individual users.

Future capabilities include trainer and client roles, client management,
reusable workout programs, assigned workouts, progress monitoring, feedback
and eventual subscription-based monetization. These are product goals, not
implemented functionality or scope for the current phase.

### Architectural evaluation criteria

- Separate identity, data ownership and authorization. A solo user owns their
  workout history; future trainer-client relationships should grant only
  explicitly authorized, scoped access, not transfer ownership or grant
  blanket access by role alone. Plan for revocation and account isolation.
- Preserve stable entity IDs, the existing set-level measurement model and
  injectable storage boundaries. Before adding synchronization, evaluate
  user-scoped schemas, relationship-based access, rules, indexes and
  migration paths. Avoid assumptions that one account can only ever manage
  its own workouts or that a user can have only one role.
- Evaluate future program templates and workout assignments separately from
  performed workout records so history remains reliable when plans change.
- Consider privacy, bounded queries, pagination, scalable relationships and
  operating costs as the product grows. Validate access control and data
  recovery with synthetic data before using real client or workout data.
- Prefer the simplest design that satisfies today's requirements and
  preserves a viable extension path. Do not introduce multi-user schemas,
  role management, billing, cloud resources or speculative infrastructure
  prematurely. Significant implementation and design decisions remain
  subject to owner approval.

### Bodyweight workout entry (issue #90, candidate)

Dips and pull-up variants should display repetitions and actual resistance
without requiring expansion. The existing per-set details choose bodyweight,
band, assisted or external load; collapsed cards show their individual
resistance and retain editable repetition slots where up to four sets fit.
Missing metadata stays unknown. Editing repetitions cannot erase extra
measurements, including when a repetition field is cleared. Longer workouts
retain a readable summary of all sets.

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
  authenticated user ID. No Firebase project had been provisioned at this phase.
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

## Phase 3 local workout storage and compact entry

The owner delegated the storage sequence decision to the coordinator and
planning task. [Issue #5](https://github.com/matijaburic/gymlog/issues/5)
records the agreed sequence. [PR #6](https://github.com/matijaburic/gymlog/pull/6)
provides local-first logging and history, with 31 passing Flutter tests and
separate successful Android and Web builds. The owner approved the compact
editor and merge on 2026-12-25. Real-device storage and signed-upgrade
verification and account-scoped recovery remain required before real-data use.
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
  draft-only raw editor inputs keyed by set ID. Optional compact editor
  metadata stores shared raw weight and four set ID slots per exercise. Older
  drafts omit this metadata and keep their original sets and raw inputs.
  Session maps keep UTC epoch milliseconds, ordered exercises and sets, and
  saved exercise names.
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
- The default workout editor follows the owner's compact entry feedback. Each
  exercise has one shared optional weight and four independent repetition
  slots. Empty slots do not create sets. Filling a slot records a set and
  clearing it removes that set. Draft metadata preserves gaps and unfinished
  text across navigation and reopening. The detailed editor keeps each set
  independently editable for weights and repetitions. It displays retained
  measurements and preserves mixed weights, weight-only sets and any number
  of ordered sets, including from older drafts or prefill.
  [Owner feedback](https://github.com/matijaburic/gymlog/issues/5#issuecomment-8064112421).


## Phase 4A — account-scoped synchronization

[Issue #7](https://github.com/matijaburic/gymlog/issues/7) tracks the
emulator-ready implementation and separate owner-approved verification.
The approved base was `18f56f0587a1b4ff4fcd9eb4fe208be556de3313`.
The owner approved merging [PR #8](https://github.com/matijaburic/gymlog/pull/8)
on 2026-12-25 after independent review, clean static analysis, 48 passing
Flutter tests, six passing Firestore emulator rule tests, separate successful
Android and Web builds, and a manual Android smoke test following clean
installation. Live recovery and legacy-schema in-place migration remain unverified. The
separate Phase 4B signed-update rehearsal is recorded below.

- SQLite and IndexedDB remain the editor and history source. Schema version 2
  moves version 1 records into local-only storage without assigning ownership.
  Authentication selects a namespace built from backend mode, Firebase project
  and UID. Account completion commits the completed payload, pending state and
  draft revision together. Active drafts and raw editor text stay local.
  Voluntary account transitions freeze new edits and drain existing local
  writes before authentication changes; failed saves require an explicit
  cancel/retry or discard decision, and failed auth releases the barrier.
- The pilot uses verified email and password with an administrator-managed
  admission document. Firestore rules enforce verified ownership and admission
  on bounded reads and immutable creates. Application validation covers nested
  fields and payload budgets. Previously authorized sessions can work offline
  when Firebase Auth still has the identity and local admission is available.
- Completed remote records use the original session ID. An equivalent existing
  record confirms an ambiguous retry. Different content is preserved in both
  places and excluded from prefill. Local and remote history use completion
  time and ID descending. Remote recovery never rewrites an active draft.
- Performed workout ownership stays with the originating UID. Future trainers
  can receive explicitly granted, scoped access through a separate relationship
  without changing the owner. The admission record governs pilot participation.
  Templates and assignments remain distinct from performed records.
- Phase 4A advances the build version to `0.3.0+3`. Android signing
  remains owner-controlled. The owner separately authorized the Phase 4B
  pilot setup; actual restore testing remains pending.

See the [runbook](SYNC_RECOVERY.md) for reproduction steps, limitations and the
verification status.

## Phase 4B — authorized pilot setup and pending verification

- A dedicated owner-approved Spark Firebase project has been configured with
  Cloud Firestore Standard in `eur3`, the reviewed account-scoped security rules,
  the two workout field index exemptions, verified email/password sign-in
  support and separate Android/Web registrations. No user workouts or pilot
  identities have been created. Runtime rule/index behavior and cross-device
  recovery remain unverified. Keep client configuration outside the repository.
- The owner cannot install a desktop app and approved storing a distinct
  persistent **pilot** signing key in protected GitHub environment secrets.
  The environment is `main`-only and requires the owner as reviewer. Its
  existence and secret names have been verified. Independent owner-held key
  recovery backup remains pending.
- The owner-approved manual pilot workflow is `main`-only and
  verifies the public signing certificate before uploading a local-only APK.
  The first two protected runs failed closed at certificate comparison.
  [PR #11](https://github.com/matijaburic/gymlog/pull/11) uses Android's
  ApkVerifier API to verify the actual signer certificate.
  [Signed +3](https://github.com/matijaburic/gymlog/actions/runs/51845482081)
  and [signed +4](https://github.com/matijaburic/gymlog/actions/runs/51852899979)
  passed all 48 Flutter tests, formatting and analysis. Independent verification
  of both downloaded APKs confirmed the same approved signer, identical app ID,
  and increasing versionCode (3 to 4). The owner confirmed an in-place upgrade
  retained completed workouts on 2026-12-25
  ([test result](https://github.com/matijaburic/gymlog/issues/7#issuecomment-8078068426)).
  Draft/theme retention and legacy-schema migration were not separately verified.
- The configured pilot build path approved for Phase 4B uses per-platform
  client configuration from protected environment secrets, validates required
  client identifiers, and uploads only encrypted configured artifacts for an
  explicitly supplied public recipient certificate. The private recipient key
  stays outside GitHub. The ordinary debug Android and Web workflows and
  default local-only signed APK remain independent. [PR #12](https://github.com/matijaburic/gymlog/pull/12)
  is merged. Both configured [Web](https://github.com/matijaburic/gymlog/actions/runs/51862632441)
  and [signed Android +5](https://github.com/matijaburic/gymlog/actions/runs/51863258380)
  pilots passed formatting, analysis, all 48 Flutter tests and encrypted
  artifact delivery. Independent decryption and APK verification confirmed the
  approved signer, app ID and versionCode 5. The APK was delivered privately.
  Live recovery, verified pilot account/admission and independent signing
  backup are still pending. No Firebase client configuration, private
  credentials, real data or signing key backup is committed or included in a
  plaintext public artifact.
- When the repository becomes private, recheck GitHub plan support for
  environments, secrets, approvals and build minutes before changing visibility.
  Plan Play App Signing and a recoverable signing key before any publication.
  A different certificate cannot upgrade an existing sideloaded install in place.

## Phase 5 — exercise-specific logging, analytics and assessments

Owner-approved scope (2026-12-26): complete the preceding progress
corrections, then develop the following focused issues independently and
submit separate reviewable PRs. Owner approval is required for every merge,
new APK, Firebase rollout, publication and actual import. All validation
uses synthetic data. No trainer/client roles yet.

- [Issue #23](https://github.com/matijaburic/gymlog/issues/23):
  preserve all 50 legacy names and IDs, add exactly the eleven approved
  variations (including machine incline chest press as Croatian Kosi
  potisak na spravi, with the original English alias), maintain alphabetical
  filtering and searches across aliases without collapsing variations.
  Introduce measurement profiles independent of existing exercise-type
  filters (strength, bodyweight, cardio, isometric, conditioning, loaded
  carry, plyometrics, mobility, assessment). Preserve the historical
  diagnostic ID in the full catalog, but exclude it from new workout
  selection; existing drafts and history are not changed. The dedicated
  body measurement UI is a later PR. KF1 remains in the legacy picker
  until its separate assessment flow is ready. This PR changes catalog
  metadata only; no workout data or wire format changes.
- [Issue #24](https://github.com/matijaburic/gymlog/issues/24): compatible
  measurement model and local reader barrier for new fields (rest, cadence,
  jump height and carry configuration). Exact existing duration, weight,
  speed, distance, fractional/whole repetitions and resistance fields remain.
  Use an explicit staged wire capability for additions; old readers must
  never silently drop newly recorded values. No live rule or flag changes.
- [Issue #25](https://github.com/matijaburic/gymlog/issues/25): dynamically
  choose editor fields by measurement profile; preserve four compact
  slots with additional sets or intervals, individual values, lightweight
  input and prefill. Cardio seconds with optional speed, metres, RPM
  and rest, no irrelevant weight; isometrics seconds and optional load;
  bodyweight reps with optional assistance/band; conditioning seconds or
  reps and optional load; loaded carries total kg, one/two kettlebells,
  unilateral/bilateral and side/overhead position, distance or seconds;
  plyometrics reps and optional height; mobility duration or notes.
  Missing fields remain unknown. User-confirmed historical shorthand
  1.15 min denotes 75 seconds; do not infer other ambiguous notation.
  Carry weights are total kg, never doubled unless explicitly written
  per kettlebell and both quantities are known.
- [Issue #26](https://github.com/matijaburic/gymlog/issues/26): modality
  analytics with actual dates, missing gaps, fractional reps, integer
  repetition-axis ticks, individual interval/set details and partial
  total labels; no estimates or invented zero. Strength max kg and total
  reps; cardio active duration, speed/distance/cadence; isometrics total
  duration, longest set and optional load; comparable carry records by
  variation.
- [Issue #27](https://github.com/matijaburic/gymlog/issues/27): separate
  account-scoped body measurements within Napredak (weight, body fat,
  muscle mass with explicit kg or percent, visceral scale/unit, waist,
  date and notes), separate dated fitness assessments (KF1, actually
  recorded max speed and VO₂max with unit and measured/estimated status,
  duration, notes). All optional; preserve histories and local fallback;
  body metrics never become exercise sets. Dedicated offline, sync and
  recovery strategy with compatibility tests; no new roles.
- [Issue #28](https://github.com/matijaburic/gymlog/issues/28): only after
  the feature approvals and successful signed upgrade and cloud recovery
  gates, prepare a private, validated, idempotent historical import for
  owner-supplied records. Reconcile dates, all sets, measurement units,
  exact IDs and ambiguous inputs. Do not commit any private data.

PRs [#29](https://github.com/matijaburic/gymlog/pull/29) through
[#33](https://github.com/matijaburic/gymlog/pull/33) were merged on
2026-12-26 after independent review and targeted regression fixes. Exact
reviewed application tree: `f70b4d03`; merged main: `8f1b8c4`.
[CI](https://github.com/matijaburic/gymlog/actions/runs/51963348313) passed
109 Flutter tests, 4 actual Chrome IndexedDB tests, formatting, analysis,
and the Web release build. All 9 Firestore emulator rule tests passed on
the unchanged proposed rules. Signed APK +10 is the next device test.
Live rules, capability activation, recovery and private historical import
remain separate acceptance gates. No real data or production deployment.

## Exercise progress analytics — owner-approved independent implementation trial

[Issue #13](https://github.com/matijaburic/gymlog/issues/13) defines the first
exercise-specific Napredak screen. The owner authorized this separate trial
after the configured builds, without waiting for manual recovery or hosting.
The owner approved and merged [PR #14](https://github.com/matijaburic/gymlog/pull/14)
on 2026-12-26 (main commit `bef4458`). The signed pilot APK +6 was later
approved together with the merged fractional repetition feature. No public
release or deployment occurred.

- Read completed workouts only from the existing account-scoped history
  provider. Reuse its access gate and recovery state; hide data during
  transitions, reset selection when the access activation changes, and
  exclude conflicting or not-yet-classified account records. Local-only data
  remains local-only. No schema, Firebase, sync, rules or signing changes.
- Select an exercise by stable catalog ID using the existing diacritic-insensitive
  search, then select an observed resistance variant when multiple variants
  exist. A recorded external load (including legacy weight-only entries) is
  comparable to other external loads, not to bodyweight, assistance or bands.
  Bodyweight, exact assistance kilograms and exact recorded band labels form
  distinct groups. A band label identifies only that recorded variant, not a
  calibrated resistance. Missing levels, unspecified resistance with no
  recorded external load, and mixed/ambiguous resistance metadata are
  descriptive only: no personal record, trend line or aggregated maximum.
  Do not infer body mass, assistance-to-load conversions or e1RM. The current
  logging editors do not expose resistance mode/assistance/band entry; this
  read-only projection uses existing stored metadata, not guesses about a
  legacy exercise name or a blank weight.
- Each completed workout containing the exercise contributes one date to the
  selected variant's timeline; other variants and missing measurements leave
  gaps. Use the maximum actual external weight; for ties, prefer recorded
  repetitions and then original set order. Keep the repetition count of that
  same set, including null. For a known non-external variant, plot the highest
  recorded repetitions in that variant only. Keep the weight record and
  repetition record within the selected comparable group. Unknown resistance
  can show an isolated single measured repetition value, and lists the recorded
  counts of multiple sets in order as text (including missing values), but
  never a record or a maximum across potentially different sets.
- Charts use elapsed time between workout completion timestamps instead of
  equal session spacing. Equal timestamps share the same horizontal position,
  and a single timestamp is centered. Null values split lines; the full
  exercise timeline (including missing values) defines the date range. Exact
  per-session values remain accessible as text.
- Compare the last two completed workouts containing the selected exercise
  without skipping missing measurements or substituting other variants.
  Weight change requires two recorded external loads; percent change requires
  a positive earlier load. Personal records and statistics use actual stored
  measurements. Preserve Croatian UI, themes and responsive layout.

### Owner clarification — total repetitions and set drill-down (issue #19)

[Issue #19](https://github.com/matijaburic/gymlog/issues/19) supersedes the
old repetition chart projection. The owner clarified on 2026-12-26 that
the repetitions chart must plot the sum of all recorded repetitions for
the exercise in each completed workout, across all sets and resistance
variants, including fractions. This is a descriptive count, not a
resistance-adjusted performance record. The weight chart still uses the
actual maximum external weight. Personal records, corresponding
repetitions at the maximum load, and selected-variant statistics are
unchanged. Missing repetition measurements do not contribute a fabricated
zero; a workout without any recorded repetitions remains a chart gap.
Display the exact decimal sum (including explicit zero) without binary
floating-point artifacts. On tap/click of either chart's actual marker,
show all sets of that exercise in original order with their recorded
measurements and resistance metadata. Expandable per-workout results also
provide access to the same details, including missing-value workouts.
Detail selection stays inline in the active account scope; no data
model, serialization, synchronization, signing or Firebase change.
[PR #20](https://github.com/matijaburic/gymlog/pull/20) merged with owner
approval after independent review on 2026-12-26. Configured signed APK +8
passed 77 Flutter tests and persistent certificate verification. The owner
confirmed the new chart and set drill-down display on the device; the
comparison and axis labels require the follow-up below.

### Owner clarification — comparison totals and integer axis ticks (issue #21)

[Issue #21](https://github.com/matijaburic/gymlog/issues/21) clarifies that
the previous/current workout comparison must display the same total
repetitions as the repetitions chart, summing all recorded sets across
resistance variants (including fractions and explicit zero, not inventing
missing repetitions). The maximum actual external weight, kg/percentage
changes and personal records retain their existing semantics. Both progress
charts use whole-number Y-axis tick values at their actual coordinates,
with readable spacing enclosing the data. Fractional data points, exact
totals and per-set details are never rounded. No storage, Firebase, sync,
signing, or rules changes. Focused change merged in [PR #22](https://github.com/matijaburic/gymlog/pull/22) with owner approval; 80 Flutter tests, analysis and Web build passed. Configured APK +9 was separately authorized; runtime acceptance remains pending.

## Phase 5B — advanced workout measurements and compatibility (issue #24)

Merged implementation (PR #30): the existing per-set model gains nullable
rest seconds, cadence RPM, jump/box height in cm, count of kettlebells,
carry laterality and carry position and optional per-set notes (including notes-only mobility). Missing values remain null; carried
weight is always the total entered, never multiplied based on count.
Legacy payloads stay identical. Reader storage version 4 is a metadata-only
barrier for version 2/3 and preserves the transactional version-1 copy.
Wire schema 3 is required only when advanced measurements exist and accepts
exact v3 records; v1 and v2 remain identical. V3 writes require both
administrator-managed advanced and fractional flags, otherwise the precise
local payload stays pending and clearly labelled. No live cloud changes.
See [compatibility runbook](SYNC_RECOVERY.md#phase-5-advanced-measurement-compatibility-proposed-issue-24).
Independent review and owner-approved merge completed.

## Fractional repetitions — merged; configured startup correction merged

[Issue #15](https://github.com/matijaburic/gymlog/issues/15) supersedes the
previous compatibility audit. The owner confirmed that 4.5 denotes four full
repetitions and one partial repetition. [PR #16](https://github.com/matijaburic/gymlog/pull/16) merged with owner
approval on 2026-12-26. Signed Firebase APK +6 was then built and delivered
privately; its configured startup failed on the owner device. The native
FlutterFire Firestore delegate requires a default Firebase app even when
using a named app. The correction ([PR #18](https://github.com/matijaburic/gymlog/pull/18),
merged on 2026-12-26 at main commit `6ade2a58`) initializes the same project as default before plugin use while preserving the original named app for Auth
and Firestore. No workout storage, scope, signer, rule or rollout changes.
Configured signed APK +7 passed the Android build and same-certificate check; the owner confirmed in-place access to the previous local history and saving fractional repetitions on 2026-12-26. The owner also requires
local-only access on initialization failure. On a failed configured bootstrap,
automatically open only the permanent `local-only` namespace, show a Croatian
local-only warning across routes and expose no account history or sync.
New edits remain device-local, never uploaded. Unknown identities and failed
account authorization after a successful bootstrap still fail closed. No scope
migration or admission changes.

- `WorkoutSet.repetitions` uses a nullable numeric value; existing integers,
  explicit zero and null retain their meaning. Exactly integral values are
  serialized as integers; actual fractions are not rounded or truncated.
  The compact and detailed editors accept decimal comma or point (including
  leading decimal separator), reject negative, nonfinite, malformed and
  out-of-safe-range values, and reject input whose decimal representation
  would change on a numeric round trip. This avoids silently turning a
  fraction into a whole number or zero. Unfinished raw editor text remains
  faithful to the entry; saved results and prefills use Croatian formatting
  without unnecessary decimal places.
- History, prefill, actual session maxima/ties, per-variant repetition
  records, unknown-variant set lists and charts consume the numeric
  repetitions. The resistance separation and date spacing from PR #14
  remain unchanged. The chart plots the actual value; textual results
  preserve all accepted digits. No estimated one-repetition maximum.
- Android SQLite and Web IndexedDB use schema version 3 as a compatibility
  barrier. Version 2 has the same stores and JSON layout; only the schema
  metadata changes, no rows or workout payloads are rewritten. Version 1
  still uses the existing transactional scoped migration. Old readers fail
  rather than read or write a database containing fractions.
- Cloud wire schema 1 remains the integer-only format; the implementation writes
  schema 2 only if a session contains a true fractional repetition. The new
  decoder accepts strict canonical v1/v2 envelopes and rejects invalid or
  unknown versions. Both share the immutable original document ID and owner
  path, so older clients cannot overwrite or delete v2. Old v1-only clients
  explicitly report incomplete recovery for a v2 document, not a fabricated
  rounded workout. Upgrading restores the previously rejected row.
- Schema 2 create is gated by administrator-only
  `syncAccess/{uid}.fractionalRepetitions == true` in the proposed Firestore
  rules and the upload transaction. Absent/false capability defers only new
  fractional uploads, retaining exact pending local bytes; integer uploads
  and reconciliation continue. Already-created documents can be read and
  acknowledged even after the capability is paused, provided ordinary
  account admission remains valid. Existing verified-owner isolation,
  append-only rules and nested client validation remain in force.
- Later, separately authorize rules deployment with capability absent,
  upgrade and validate both Android and Web readers before enabling v2 for a
  synthetic account, and test cross-device fractional recovery plus stale
  clients. Disable the capability to pause new v2 creates; do not roll back
  readers or downgrade local storage. Production rules/admission and actual
  data remain unchanged. See [the runbook](SYNC_RECOVERY.md) for
  the rollout and rollback procedure.

Real training notes remain private and unmodified. Import only with owner
approval after the live recovery, signing backup and signed-upgrade gates
pass. Validate fractional source values without inventing or rounding them.

## Phase 5C — adaptive workout entry (issue #25, merged)

The compact row keeps four optional set slots, using repetitions or duration
according to the selected exercise's measurement profile. Cardio never
offers a new weight field; strength keeps its established kg/reps row.
Expansion provides per-set fields, more than four sets/intervals, optional
assistance and band, duration or reps for conditioning, isometric weight,
distance/speed/cadence/rest, jump/box height, mobility notes and carry
configuration. Enter seconds or explicit minutes:seconds (1:15 is 75 s);
ambiguous decimal duration text is not guessed. Imported legacy notation is
handled separately. Carry kg is always total kg, and equipment count, side
and position remain unknown unless explicitly recorded. Existing off-profile
values remain visible as saved legacy measurements in detailed view and are
not reinterpreted. A conflicting or advanced set cannot enter a destructive
compact edit. Raw draft text and slot order survive offline restoration.
This change depends on the separately reviewed catalog and model PRs.
No live Firebase rule/flag changes, public release or real import. Signed APK
+10 is a separate private device-test build.

### Pending compact input correction (issue #35)

Android acceptance found ambiguous duration labels, long exercise names
splitting inside words, and four-set legacy duration rows hiding their
inputs. The proposed correction labels slots 1–4 with a single duration
unit, moves long names above the row when needed (superseded by issue #41), and edits duration in
retained set maps without reinterpreting or discarding other measurements.
Owner also requested hiding Disanje from the selectable workout catalog;
its stable ID and existing history/drafts remain intact. Detailed editing,
previous history, local persistence and cloud gates remain unchanged. Device acceptance and owner-approved release are pending.

## Phase 5D — modality-specific progress (issue #26, merged)

Strength retains the existing best actual weight, selected-resistance
personal records, and exact total repetitions across sets. Any total with
missing set measurements is explicitly partial (hollow marker, broken line
at full/partial transitions, and detail/comparison labels). Cardio uses
active duration excluding rest, recorded maximum speed and cadence, and
recorded distance total; isometrics use total and longest recorded duration
and actual added load. Conditioning, plyometrics and mobility use only
their relevant recorded values. Carry charts are scoped to the recorded
count/laterality/position configuration, never multiply recorded total kg,
and suppress records for unknown configurations. Carry distance and
duration totals are descriptive, not resistance-adjusted records. All chart
points preserve the actual session dates and expose every ordered set,
including legacy off-profile measurements. Missing values are gaps and no
e1RM or other estimates are introduced. No persistence or cloud changes.

## Phase 5E — body measurements and fitness assessments (issue #27, merged)

Napredak has three sections: Vježbe (existing default), Mjerenja (body
measurements), and Testovi (fitness assessments including KF1). Both
Dijagnostika and KF1 retain their stable exercise IDs and historical
workouts but are unavailable for new workout selection. Body records and
fitness records are separately typed, dated and stored apart from exercise
sessions. Every numeric measurement is optional and missing remains null.
Body weight is kg, fat is percent, muscle mass explicitly kg/percent,
visceral fat includes its recorded scale/unit if known, and waist is cm.
Fitness speed is km/h, test duration is seconds, VO₂max only when explicitly
entered with ml/kg/min, and measurement/estimate status is optional. No
calculated VO₂max, inferred historical values or trainer roles.

The dedicated health namespace reuses the established transactional
offline row storage without mixing with workout scopes or changing schema
4. Health scope keys begin with health-v1: and include the existing
environment/project/UID scope (or separate local-only scope). Workout
history, drafts, prefills and recovery remain unchanged. Versioned,
strictly validated, immutable body/fitness records use a distinct
users/{uid}/healthRecords collection with owner-only admission and a
separate admin-managed healthRecords capability. The flag is absent or
false by default: local saves remain pending, with explicit UI status.
Health history recovery and upload both require the flag and matching
verified account; unknown/incomplete/conflicting records are not silently
overwritten. Date-only values are independent of timezone; same-date
ordering is not inferred. Charts and changes use recorded values and
separate incompatible units/scales and VO₂max sources. Unknown scales
are descriptive, not compared. No real data, deploy, flag enablement, APK
or release by this PR. See SYNC_RECOVERY.md for the staged rollout gates.

Review regression coverage: confirming a workout picker change preserves
existing archived Dijagnostika/KF1 draft entries, ordered sets and raw inputs;
malformed health rows are retained and isolated without blocking unrelated
valid uploads and recovery. No new cloud resources or rule changes.

## Previous workout reference in the editor (issue #37, proposed)

Show a read-only reference directly beneath the selected exercise, with the
local date of its last completed occurrence and each recorded set in order.
Use the exact stable exercise ID and the same eligible account-local history
as prefill, excluding unresolved conflicts; do not skip an occurrence with
missing measurements or use a related variation. Preserve fractional reps,
all sets and intervals, and only recorded measurements (kg, reps, seconds,
speed, distance, cadence, rest, assistance, carry metadata and other exact
fields). Keep the existing compact inputs and detailed editor unchanged;
editing a current set cannot mutate the reference. Recovery refreshes the
reference, including when a pending upload becomes conflicting without a
history-version increment, and account transitions discard the previous
account's view. No
schema, Firestore, synchronization protocol, signing or permission changes.
Completed workout deletion is not yet supported; it requires a separate
account-scoped sync and recovery design, not local-only removal.

## Completed workout deletion (issue #39, proposed)

The owner requests a deletion action in completed History before the next
APK. Confirm the selected dated workout. A local-only deletion transaction
replaces only that row with a payload-free ID marker. For a signed-in scope,
locally commit a hidden pending intent with the exact original bytes; exclude
it immediately from History, Progress, previous-exercise reference and
prefill, but visibly report that cloud deletion is pending. A conflict with
a different or malformed remote record refuses deletion and preserves the
local data with an explicit conflict label. Do not edit that record or silently
pretend it was removed. Existing drafts and health records stay independent.

The existing transactional record store is reused. Reader schema 5 is a
metadata-only barrier (same stores and existing row representation); schema 4
and older readers fail closed rather than interpret pending deletion payloads.
A separate owner-only `workoutDeletion` admission capability controls creation
of immutable schema 4 cloud deletion markers under the same workout ID.
The marker contains only owner, ID, original completion milliseconds for
stable query order, schema version and server deletion timestamp; it replaces
all recorded workout content. Creation for an absent document also prevents a
stale queued upload from later recreating that ID. A remote transaction checks
existing actual content for equivalence before replacing it. The marker is
never updated or deleted by the client. Recovery and upload recognition always
consume a valid marker, even when the new-write capability is paused, clearing
local confirmed or explicitly authorized valid deletion payloads and
preserving the marker. Conflicting, unconfirmed or malformed local payloads
are quarantined in a hidden terminal state, never uploaded or shown. The
original intent envelope must pass strict canonical local/domain validation before a marker
can be written. Unreadable local counterparts are kept as conflicts with exact
bytes and isolated from workout views without blocking other rows in recovery.
In-flight stale reads cannot
restore a locally pending or confirmed deletion. Older cloud clients cannot
write over a marker but do not understand it and may display stale local
history until upgraded; do not enable deletion for a pilot account before all
its active readers are updated. No physical forensic erasure guarantee.
No live rule, capability, release, or real workout deletion in this PR.

## Consistent exercise card layout (issue #41, merged)

Owner Android feedback requires the exercise title/toggle on its own first
row for every exercise, including short names, with compact primary fields
below. Keep four optional slots, modality-specific inputs, full-width aligned
fields and accessible wrapping at larger text scales. The last completed
exercise reference follows current inputs in both compact and expanded views.
No changes to stored sets, draft metadata, history, account scope or Firebase.

## Compact completed workout history (issue #43, merged)

Owner feedback: display only the recorded workout date in History, retaining
sync status but not time of day. Match the editor's visual hierarchy: exercise
headers and read-only ordered set tiles, using shared weight only where all
recorded weights match, duration-specific slots for simple intervals and
complete labelled actual measurements for mixed sets. Wrap responsively,
preserve fractional and zero values distinctly from missing measurements,
and show every recorded set without a four-slot cap. Technical import notes
and original source lines remain intact and available in a collapsed notes
section instead of cluttering normal history. Existing deletion behavior,
account boundaries and stored data are unchanged. Completed-workout editing is
tracked separately in issue #44. [PR #45](https://github.com/matijaburic/gymlog/pull/45)
was independently reviewed, validated and merged to `main` at `c8922a00`.

## Completed workout corrections (#44, proposed)

History opens a separate transient editor for the selected completed workout.
Use the existing compact exercise editor, preserve dates/identity and original
import provenance, permit adding/removing exercises and correcting set values.
Cancel leaves history and any active draft unchanged. Local account mutations
are transactional and cloud corrections use the opt-in revision schema described
in SYNC_RECOVERY.md. Conflicts preserve both versions and block new edits;
cloud rules and `workoutEditing` remain off pending separate owner approval.
The owner approved merge of PR #46 and signed APK +14 after integrated
validation and independent review; no Firebase rule deployment or capability
enablement is included in that approval.

## Phase 6 — trainer and client profiles (issue #47, proposed)

The owner approved self-selecting a trainer role on 2026-12-28. Trainers
retain their existing personal workspace and can create private coaching
profiles without requiring the client to register. Account identity, workout
ownership and coaching subjects must stay distinct. A later registration
must be able to link the original client profile with explicit consent and
without duplicating or losing records. The existing verified-email pilot
admission remains distinct from role selection. Opening public registration,
production rule deployment and rollout remain separate approvals.

The first focused candidate adds online-only self-selection for eligible
existing accounts and a private roster with stable random IDs, name,
optional contact and notes, editing, search, archive and restore. It does
not yet register new Auth accounts, link accounts, or log coached workouts.
Use a separate default-off owner pilot capability for rollout; this is not
administrator approval of the role itself. No personal workout schema or
local database changes. Subsequent implementation must introduce explicit
client context for editor, previous results, history, progress and health
records, then consent-based invitation and revocation without changing
existing personal ownership. See [the trainer design](TRAINER_CLIENTS.md).

### Phase 6B candidate — client-scoped coaching (#51)

The candidate introduces an explicit selected-client workspace, isolated
local keys and a subject-bound Firebase adapter. The signed-in trainer UID
remains the actor and original record author. A new immutable unlinked
subject authorization document verifies the exact active roster client;
the separate coachingWorkspace rollout capability is default off. No
client account link, signup, or shared access yet. Personal history,
drafts, measurement paths and wire versions remain unchanged. See
[trainer/client architecture](TRAINER_CLIENTS.md#phase-6b-candidate--unlinked-coaching-workspaces-51)
for the storage and privacy boundaries, offline/revocation caveats,
compatibility and rollout. No production changes.

### Phase 6C candidate — registration (#53)

Profile offers account creation with optional selection of trainer role.
Email verification and existing pilot admission remain mandatory for cloud
data, and the trainer capability still gates the ordinary self-role write.
The requested role preference is exact-UID scoped, not an authorization
claim. Registration uses the existing draft-drain account transition;
verification failure offers resend instead of trying to create the account
again. No production auth settings or rules are changed by this candidate.

### Phase 6D candidate — existing client account linking (#54)

Linking is explicit client consent through an expiring cryptographic code,
an atomic three-document claim and a default-off coachingLink capability.
The subject identity, original trainer attribution and all actual exercise/
health values remain stable. Trained-client history has separate read-only
server-backed navigation in Profile; the trainer continues the same
subject-scoped editor while authorized. Explicit revoke stops prospective
trainer access and retains the linked client's authorized synced history.
No public self-admission, shared offline cache, automatic matching or mixed
author writes. See TRAINER_CLIENTS.md for rollout and limitations.

### Installed version display (#50)

Profile reports the actual installed Android package versionName and
versionCode through a read-only PackageManager channel. Web reports the
running bundle's Flutter-injected build name and number, including CLI
release overrides rather than hard-coding the manifest version or fetching
a potentially newer deployment's version.json. Failure hides the footer;
no estimated build number, dependency, network or signing changes.

### Private historical workout import (issue #59)

Allow users and trainers to paste their dated workout notes, inspect the
normalized CSV and exact destination, correct ambiguous measurements and
add missing custom exercises before confirming. Reuse scoped local-first
history, preserve actual dates and measurements, and never send notes to
external parsing services or public artifacts. The initial local foundation
is documented in [WORKOUT_IMPORT.md](WORKOUT_IMPORT.md); it is not released.

Custom exercises use an immutable normalized-name key in an actor-private
catalog, with descriptive measurement metadata in the stable exercise ID
for linked history. New signed-in definitions require confirmed server
creation; local-only definitions remain local. The import dialog captures
the exact personal/client activation and preflights duplicate dates before
creating any new definitions or inserting a bounded atomic workout batch.
The pre-release fingerprint uses byte-canonical numbers across native and
Web; import CAS also checks the entire scoped history snapshot transactionally.
Explicit catalog creation denial suppresses offline admission while retaining
private definition bytes.

### Coaching workspace clarity (issue #60)

The active coaching client must be visually unmistakable across tabs.
Use a distinct client label and prominent full-name heading in the active
workspace banner, including narrow phones and both themes. Do not expose
the name when access is unavailable or revoked; retain the explicit
return-to-personal control.

## Phase 7 — owner-approved scope (2026-12-29)

The +16 integration in PR #64 is merged (main `dd1ff784`). The owner reports
successful historical workout import; do not duplicate that import. No real
workout data or user-specific details belong in validation or the public repo.
Independent workstreams: Web Hosting/sync acceptance (issue #65) and personal /
trainer workout templates then immutable multi-day client assignments (issues
#66 and #67). Hosting must remain on the existing free Spark project, maintain
verified closed admission, use a separate static Hosting config and preserve
all existing data. See [Hosting acceptance](WEB_HOSTING.md). Publication,
production rules, any new APK, and merging remain owner-gated. Independent
signing backup and physical cross-platform recovery need actual evidence.
Planned measurements must never implicitly become completed results; linked
client write access requires a separate ownership and authorization review.

## Phase 7B1 — reusable template reviewed implementation (#66)

Grounded on merged +16. Personal and trainer-owned template plans are distinct
from actual sessions, stored under a versioned actor-private local namespace in
existing transactional SQLite/IndexedDB. Trainer templates follow the actor,
not the selected coaching subject. All access captures the active workspace
and rejects late actions following account/subject changes. Existing workout,
health and custom catalog stores and cloud wire/rules remain unchanged.
A template start creates the normal draft atomically with blank actual sets and
an immutable, local planned snapshot shown separately in the existing editor.
No target becomes a completed result without deliberate actual input.
Templates can be created, edited, duplicated, reordered, archived/restored and
copied from completed history. Template cloud sync is not claimed or enabled;
local-only status is explicit in the UI. Program assignments are implemented locally; linked client access remains
design-only pending a reviewed ownership/storage model.

## Phase 7B2 — reviewed trainer programs (#67)

Adds a trainer-owned reusable multi-day program library, immutable program/day
assignment snapshot for the exact current coaching subject and collision-safe
reserved actual workout IDs. Actual completion is derived only from saved
non-conflicting completed history for that subject; editing plans or viewing
an assignment never records a result. Trainer creation from Profile, client
assignment and starting from the compact editor are separate from personal
workouts. Planned templates/programs remain local-only; the
[linked client and cloud authorization proposal](WORKOUT_PROGRAMS.md) is
explicitly design-only. No production rules/wire changes or independent client
logging are included. Independent review passed; owner approved merge and private +17 builds.

### Phase 7 Android release build correction

Keep the native integration-test SDK plugin outside the normal release
manifest and lock, and materialize it only in disposable debug acceptance CI
with a verified test-only lock overlay. The real tests remain unchanged.

### Android in-app Back navigation (issue #74, candidate)

Android system Back should unwind the visited top-level destinations before
exiting GymLog. Record only destination paths, leaving one active shell and
preserving existing account/workspace authorization, the draft store, and
normal dialog navigation. Web keeps GoRouter's existing browser navigation;
reselecting the same destination does not add a history entry.

### Phase 8 workflow decision

Owner requests a simple complete trainer-client workflow, with actual workout
entry and feedback tied to assigned immutable program snapshots. Cloud sync,
linked-client authorization/ownership review, actual execution and feedback
will be separate reviewed changes. Preserve existing imported records,
account isolation, offline operation, and the Spark plan. Do not overwrite
completed records with planned values. The #73 UX correction clears only the
active draft via CAS and reuses the plan editor for inline program days; it
does not change the cloud schema or authorize production rollout.

Phase 8B candidate (#76): actor-owned personal/trainer templates, trainer
programs and immutable coach-subject assignment snapshots use separate
default-off cloud plan collections. The v1 local namespaces stay intact; a
separate per-scope confirmed cloud mirror enables three-way reconciliation
and conflict-safe retry. Completion is derived from actual workout history,
with pending results explicitly labeled. See WORKOUT_PROGRAMS.md for limits,
rules and rollback boundary. Linked-client writes remain a distinct reviewed
design/implementation in #77.

Authoritative plan access/session denial writes a scope-specific durable
barrier in the mirror and retires the applicable live account/coaching
activation. Offline or disabled rollout cannot clear a known denial; only a
successful server collection read can release its exact barrier. Existing
local plans and confirmed mirror values are not deleted or overwritten.

Phase 8C authorization foundation (#77, design independently approved):
create-only reciprocal typed day/reserved-workout bindings, exact current
client consent at the immutable invitation identity, and dual default-off
linkedExecution gates. The foundation grants only authorized linked plan
reads; client workout creation remains denied until the separate execution
slice and mixed-version reconciliation are verified. No production rollout.

The linked-program source uses exact membership receipts and fresh server
reads, validates reciprocal typed grant pairs and their equal creation
stamp, and publishes days idempotently per pair from the selected confirmed
immutable assignment. The Croatian plan view asks for explicit reversible
consent, reads no plans without it, and clears plan UI on access change or
backgrounding; it never stores the trainer's plans in personal archives.
Actual client logging is still the following slice.

Phase 8C actual execution candidate: client-only actor-scoped stores hold
already-started drafts and pending actual workouts; the immutable v6
canonical envelope preserves the real actor and reserved assignment day.
The ordinary compact editor accepts actual measurements independently of
planned values. Fresh server reads check authorization before a new start
or upload; local recovery preserves accepted inputs. Upgraded trainer sync
atomically quarantines superseded local content and exposes the canonical
winner. Independent execution rollout requires linkedWorkoutWrite as well
as linkedExecution for both participants, and verified upgraded readers.
No production capabilities have been enabled. The exact +18 test confirmed
new v6 is safely rejected rather than silently interpreted as legacy.

#77B review correction: strict staged validation proofs are private temporary
copies and never grant subject write authority. The canonical v6 create
requires exact root equality plus renewed membership/consent/grant checks.
Proof leaves and joins are bounded to the Firestore Rules expression/read
limits. Derived copies are cleaned after use; a failed/oversized actual stays
locally editable or pending and cannot claim a reserved ID. The linked local
writer retirement lease is exact actor/environment/project/relationship,
keeps accepted fractional measurements across account switches and blocks
same-scope reopen until its captured CAS write settles. Legacy data is not
changed.

Phase 8D candidate stores trainer feedback independently of workouts
under exact coaching subject/workout/target with deterministic target IDs,
immutable trainer identity, revision CAS, server-managed timestamps and
default-off trainerFeedback gate. No client writes; existing linked
historical read contract is preserved. New comments stop after revocation.
A separate Croatian feedback dialog opens from verified coaching history
or linked client history, with general/exercise targets and explicit
save/retry. Private data clears on account/background change. Feedback
uses fresh server authorization, not personal history or a foreign cache;
offline workout logging remains unchanged.
Explicit save access/session denial or unclassified errors hide prior server
feedback and disable saving until renewed authorization; only the active
actor’s unsaved changes are retained. The Web transaction returns a typed
read-only CAS outcome, raising conflicts outside the JS callback boundary.

### Explicitly share personal history with a linked trainer (#84, shipped +20)

Owner requested sharing imported personal workouts and a private/share choice
for each new personal workout. Preserve one actual personal record, existing
coaching records, current account isolation and free Spark. The user can also
act as a trainer independently. See [sharing design](PERSONAL_WORKOUT_SHARING.md).
The opt-in referenced history, default-off capability, independent review and
synthetic Chrome acceptance passed; PR #85 merged and shipped as +20 on
2027-01-02. Exact Firestore Rules and Web publication were verified, with the
owner capability enabled only for the verified owner. Physical linked-trainer
acceptance remains pending.

### Active workout completion marks (#86 candidate)

The workout editor has a reversible checkmark for each entered valid set or
interval and a derived all/partial/none exercise indicator in the header.
Marks follow stable set IDs, stay in the local draft (including offline
recovery), and disappear on removal or invalid input. Blank slots cannot be
marked. Both the compact row and expanded editor use the same draft state;
completed-history edits omit the controls. Marks track workout progress only:
existing finish validation, actual measurements, completed history, templates,
assignment completion and the Firebase wire schema do not change.
