# GymLog roadmap

See the [project context](PROJECT_CONTEXT.md) for requirements and approved
decisions and the [development guidelines](../AGENTS.md) for the ongoing process.
Track individual tasks in [GitHub Issues](https://github.com/matijaburic/gymlog/issues).

Phase 4A is the latest owner-approved implementation phase. The owner
approved [PR #8](https://github.com/matijaburic/gymlog/pull/8) for merge on
2026-12-25 after the code review, automated checks, separate release builds,
and manual Android smoke test. Phase 4B pilot provisioning has started with
owner approval. Local-only signed APK update continuity is verified. Complete live recovery
and signing-key backup verification next.
Real-data use remains gated by verified account recovery and persistent APK
signing.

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

## Phase 3 — local workout logging and compact entry

- Candidate [#90](https://github.com/matijaburic/gymlog/issues/90): bodyweight
  cards retain editable repetition slots and per-set resistance details after
  selecting band assistance or added weight. Larger set lists show every
  measurement summary. Existing set identities and other measurements are
  preserved; pending review and owner approval for the next release.


- Local workout drafts, per-set editing, completed history and prefill use
  transactional Android and web storage.
- The compact exercise row uses one shared weight field and four repetition
  inputs. Filled boxes save individual sets. Detailed editing retains mixed
  weights, longer set lists and other stored measurements.
- [PR #6](https://github.com/matijaburic/gymlog/pull/6) closes
  [issue #5](https://github.com/matijaburic/gymlog/issues/5). Independent
  static review completed and the shared-weight transition defect was fixed.
  The final application code at `a3cfd1a` passed formatting, static analysis,
  all 31 Flutter tests and separate [Android APK](https://github.com/matijaburic/gymlog/actions/runs/51791741769)
  and [Web](https://github.com/matijaburic/gymlog/actions/runs/51791981730) builds.
  Owner approved the compact APK UI and merge.
- Real-device Android restart and signed-upgrade rehearsal, browser offline
  editing and commit, same-origin reload and stale-tab behavior remain
  runtime verification tasks. At Phase 3, Firebase synchronization and
  production signing were not provisioned.
- Synthetic data only until the documented recovery test and Android signed
  upgrade rehearsal pass. The owner controls pilot signer access and approves
  any clean test-device installation after a certificate mismatch.

## Phase 4 — synchronization and persistent signing

- **4A, emulator-ready implementation.** [Issue #7](https://github.com/matijaburic/gymlog/issues/7)
  covers scoped local storage, preserved local-only records, Firebase emulator
  authentication and synchronization, recovery, rules and a higher Android
  build number. Independent review and the targeted account-transition fix
  passed; all 48 Flutter tests, static analysis, formatting, six Firestore
  emulator rule tests, and separate Android and Web release builds passed.
  Actual device/browser migration, Android-to-fresh-Web recovery and signing
  continuity remain runtime acceptance gates. See the [runbook](SYNC_RECOVERY.md).
  Owner approved merging PR #8. Phase 4B setup and live actions require
  separate authorization.
- **4B, separately authorized verification (in progress).** Dedicated free
  Spark project, default Firestore Standard in `eur3`, reviewed security rules,
  workout field exemptions, verified-email/password provider, and separate
  Android/Web registrations have been configured. No users or workout records
  have been added. The owner-approved persistent pilot signer is stored in
  protected GitHub environment secrets, with main-only access and owner review.
  An independent recovery backup has not been verified. The owner approved
  merging the signed pilot workflow and targeted corrections
  ([#9](https://github.com/matijaburic/gymlog/pull/9),
  [#10](https://github.com/matijaburic/gymlog/pull/10),
  [#11](https://github.com/matijaburic/gymlog/pull/11)). Two local-only
  builds ([+3](https://github.com/matijaburic/gymlog/actions/runs/51845482081),
  [+4](https://github.com/matijaburic/gymlog/actions/runs/51852899979))
  passed formatting, analysis, all 48 tests, and exact signer verification.
  The owner confirmed the in-place update retained completed workouts.
  Legacy schema migration and draft/theme retention remain separately unverified.
  The owner-approved configured-build [PR #12](https://github.com/matijaburic/gymlog/pull/12)
  is merged. The separate [Web pilot](https://github.com/matijaburic/gymlog/actions/runs/51862632441)
  and [signed Android +5 pilot](https://github.com/matijaburic/gymlog/actions/runs/51863258380)
  passed formatting, analysis and all 48 Flutter tests. Encrypted artifacts
  were independently decrypted; the actual Android app ID, versionCode and
  approved signer were verified and the APK was delivered privately.
  Next: verified test account and admission, live Android-to-fresh-Web
  recovery and reverse direction, offline/restart, Web same-origin migration
  and stale-tab behavior, independent recoverable signing backup. No live
  admission or recovery yet.
  Keep actual Firebase client config outside Git and plaintext public artifacts.
  No release or deployment until explicit owner approval.
- Use synthetic data until verified account recovery and an in-place signed
  upgrade have both passed. Phase 5 starts only with owner authorization
  after those gates and the independent owner-held signing-key backup pass.

## Exercise progress analytics — merged

[Issue #13](https://github.com/matijaburic/gymlog/issues/13) and
[PR #14](https://github.com/matijaburic/gymlog/pull/14) were completed and
merged with owner approval on 2026-12-26. Napredak includes searchable catalog
selection, actual session maxima and corresponding repetitions, separate
charts, current/previous results, personal records and valid kg/percentage
changes. Resistance variants and exact assistance levels/band labels remain
separate. Charts use actual elapsed dates and keep missing measurements as
gaps. No e1RM. 65 Flutter tests, 17 Chrome tests, analysis and Web release
build passed on the approved correction head. The owner later approved
[configured APK +6](https://github.com/matijaburic/gymlog/actions/runs/51928428941),
which includes analytics and fractional entry.

### Follow-up: total repetitions and all-set details (issue #19)

The owner clarified that the repetitions chart must plot the exercise's
total recorded repetitions per completed workout, including fractions
and every resistance variant. A tap/click on either chart marker must show
all recorded sets in order. The maximum-load chart and existing
variant-specific records and statistics stay unchanged; null gaps and
account isolation remain intact. [Issue #19](https://github.com/matijaburic/gymlog/issues/19)
was implemented in [PR #20](https://github.com/matijaburic/gymlog/pull/20),
merged after independent review and owner approval on 2026-12-26. Signed
configured APK +8 ([build](https://github.com/matijaburic/gymlog/actions/runs/51946709578))
passed 77 Flutter tests and same-certificate verification. The owner
confirmed the chart and ordered details display.

[Issue #21](https://github.com/matijaburic/gymlog/issues/21) is the follow-up:
previous/current workout comparison uses total repetitions (not only the
best set); both charts have integer-only numeric Y-axis ticks while exact
fractional data points and details remain unchanged. Preserve personal
records, kg change, account scope, storage and sync. Pending focused PR
review and owner-approved merge.

## Fractional repetitions — merged; configured startup correction merged

[Issue #15](https://github.com/matijaburic/gymlog/issues/15) tracks the owner-approved
fractional repetition requirement. [PR #16](https://github.com/matijaburic/gymlog/pull/16) merged with owner
approval on 2026-12-26. Both editors, history, prefill and analytics support
decimal reps, a non-destructive local reader barrier and an administrator-gated
wire rollout. Signed configured APK +6 passed 73 Flutter tests, analysis,
formatting and persistent certificate verification. The owner reported that
history is inaccessible due to a configuration error ([issue #17](https://github.com/matijaburic/gymlog/issues/17)). The locked native
Firestore delegate requires a default Firebase app even for a named app;
this focused correction initializes the same project as default while keeping
Auth and Firestore on the existing named app. If Firebase initialization
fails, the owner requested automatic access to the existing `local-only`
scope with an explicit local-only notice; account-scoped data and sync remain
blocked. No database or scope changes.
[PR #18](https://github.com/matijaburic/gymlog/pull/18) merged after independent
review and owner approval; configured signed APK +7
([build](https://github.com/matijaburic/gymlog/actions/runs/51938960302))
passed the Android checks and persistent certificate verification. The
owner confirmed signed-out local history retention and fractional entry
on +7. Verify draft/restart and actual cross-device recovery separately.
Do not uninstall or clear storage. No rule deployment or fractional cloud capability enablement has
occurred. Continue separate Android/Web recovery and signer backup gates.
Real-data import remains gated by Phase 4B recovery and signing backup.

## Phase 5 — exercise-specific logging, catalog, analytics and assessments

Owner approved the expanded requirements on 2026-12-26 after the
progress corrections. PRs remain separately reviewable, with no merge,
new APK, Firebase rule/flag deployment, publication or actual private
data import without owner approval.

1. [#23 Catalog and measurement profiles](https://github.com/matijaburic/gymlog/issues/23) — preserve 50 legacy IDs/names; add the eleven approved
   variations and aliases; hide Dijagnostika only from new workout
   selection. Define profile metadata for subsequent work. Merged in PR #29.
2. [#24 Measurement compatibility](https://github.com/matijaburic/gymlog/issues/24)
   — extend the set model as needed while preserving existing snapshots,
   local-only operation, account isolation, exact fractional repetitions,
   storage and wire compatibility, with staged rollout safeguards.
3. [#25 Adaptive workout editor](https://github.com/matijaburic/gymlog/issues/25)
   — use profile-specific input, seconds for cardio, four compact slots
   and extra sets/intervals, individual resistance/carry fields and
   prefill; no reinterpretation of saved data.
4. [#26 Modality progress](https://github.com/matijaburic/gymlog/issues/26)
   — actual duration/speed/distance/cadence, isometric duration/weight,
   comparable loaded carry variants, complete details and partial-total
   labels, preserving strength analytics and fractional values.
5. [#27 Body measurements and fitness assessments](https://github.com/matijaburic/gymlog/issues/27)
   — dedicated account-scoped storage, optional explicit measurements,
   charts and history under Napredak, separate KF1 tests, with offline
   safety, compatibility and recovery tests. No trainer roles.
6. [#28 Private historical import](https://github.com/matijaburic/gymlog/issues/28)
   — after feature approval and actual Firebase recovery/signer safety
   verification, validate the owner-supplied data privately, preserve
   exact dates, IDs, ordered measurements and missing values, dry-run an
   idempotent import and obtain explicit owner approval before any
   actual write. Never commit personal data.

Phase 5 issues #23–27 are implemented, independently reviewed and merged
in PRs #29–33. Final review and synthetic CI passed (109 Flutter tests,
4 Chrome storage tests, 9 Firebase emulator rules tests). Next: private
signed APK +10 device test, then separately approved cloud rule/flag
rollout and restore proof before issue #28.

See [Phase 5 requirements](PROJECT_CONTEXT.md#phase-5--exercise-specific-logging-analytics-and-assessments).
No actual import or new cloud deployment has occurred.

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

## Phase 5B compatibility checkpoint (issue #24, merged)

Advanced workout-set metadata (rest seconds, cadence, jump/box height,
carry count/side/position) is defined independently from the logging UI.
Schema 4 blocks older local readers without rewriting rows; wire v3
requires both administrator-controlled capability flags and preserves v1/v2.
Focused review and owner-approved merge completed. No live rules or flags
enabled. See the [runbook](SYNC_RECOVERY.md#phase-5-advanced-measurement-compatibility-proposed-issue-24).

## Other planned or deferred work

- Custom exercise creation and persistence.
- Completed workout editing and further progress analytics.
- Offline PWA startup.

## Phase 5C editor checkpoint (issue #25, merged)

Profile-based compact four-slot entry and detailed per-set/interval editing
are merged after independent review. Storage and cloud rollout gates
remain unchanged; modality analytics and dedicated assessment records are
merged separately.

## Phase 5D progress checkpoint (issue #26, merged)

Modality-specific progress charts, partial-total indicators and carry
configuration selection are merged after focused review. Preserve dates,
set details, actual values, existing strength semantics and account gates.

## Phase 5E measurements and assessments checkpoint (issue #27, merged)

Dedicated date-only body/fitness entry, history, charts and changes;
separate local health namespace and staged account-scoped cloud recovery.
Archive KF1 from new workout selection without rewriting existing records.
Local scope isolation, exact unit validation and proposed healthRecords
rule capability passed independent review and synthetic tests. Import remains gated
behind all Phase 5 approvals and the verified signing and recovery process.

## Android +10 acceptance correction (issue #35, pending)

Owner feedback: keep the primary duration boxes visible, label slots 1–4
with seconds separately identified, and give long exercise names room on
narrow phones. Archive Disanje from new workout selection without removing
existing data. A focused UI correction and synthetic regression tests are
pending review and acceptance; no new APK or cloud rollout is approved.

## Previous result reference (issue #37, merged)

Show the most recent completed result of each selected exercise below its
input row: date and all ordered sets/intervals, with actual recorded units.
Reuse eligible local history and retain the compact editor. PR #38 passed
independent review and was merged with owner approval for APK +12.

## Completed workout deletion (issue #39, merged)

Owner requested deletion before the next test APK. Confirm in History, hide
from all workout views locally, persist the pending delete offline, replace
only a matching remote workout with an immutable minimal marker, and recover
markers on newer devices without resurrection. Keep the deletion capability
separate and off until reviewed and tested. See the rollout plan in
SYNC_RECOVERY.md. PR #40 passed independent review and was merged with owner
approval for APK +12. Cloud rules and deletion capability remain gated.

## Uniform exercise headers (issue #41, merged)

Owner feedback: always put the exercise title on its own row and the primary
measurement fields below, including short exercise names and cardio. Preserve
compact slots and responsive/accessibility behavior. Show previous results
below current fields even in expanded detail. Focused UI-only follow-up;
review passed; PR #42 merged with owner approval for signed APK +13.

## Compact completed workout history (issue #43, merged)

Date-only history with exercise headers and compact read-only set tiles.
Preserve all recorded measurements, notes and provenance; keep source notes
collapsed. Retain sync and deletion status; no storage or rules changes.
Completed-workout editing (issue #44) is a separate safety-reviewed task.
PR #45 passed independent review and
[Web validation](https://github.com/matijaburic/gymlog/actions/runs/52123053339);
merged to `main` at `c8922a00`.

## Completed-workout editor (#44, proposed)

Independent follow-up to compact History. Review the isolated editing flow,
revision/provenance model, transactional local and cloud CAS, local reader
migration, synthetic recovery/conflict rules and the default-off rollout.
PR #46 passed independent review and [Web/Chrome validation](https://github.com/matijaburic/gymlog/actions/runs/52124630075)
on its standalone head. Owner approved merge of both PRs and signed APK +14;
combined validation and focused independent integration review precede merge.
Rule deployment and pilot editing capability enablement require separate
approval. No edits to imported real workouts in validation.

## Phase 6 — trainer and client management (issue #47)

[Issue #47](https://github.com/matijaburic/gymlog/issues/47) was opened
2026-12-28. The owner approved self-selected trainer roles. The first
candidate ([issue #48](https://github.com/matijaburic/gymlog/issues/48)) is private roster and role opt-in for admitted accounts
(default-off rollout), followed by scoped workout/health storage and
recovery, new account registration and secure consent-based linking.
The existing personal experience must remain unchanged. No production
changes or APK are authorized with the candidate. See the
[design and rollout plan](TRAINER_CLIENTS.md).

### Phase 6B — coaching workspaces (candidate, #51)

[Issue #51](https://github.com/matijaburic/gymlog/issues/51): select an
unregistered client, reuse the adaptive workout editor, previous workout,
history, progress, body measurements and fitness tests under a separate
coaching subject and scoped sync. Existing personal storage stays intact.
Requires review, synthetic isolation/runtime tests and separately approved
rollout. Registration and consent-based linking remain subsequent work.
[Issue #50](https://github.com/matijaburic/gymlog/issues/50) tracks the
actual installed version/build number for the next planned APK.

### Phase 6C — verified signup (candidate, #53)

Offer personal/trainer choice during email/password account creation. Preserve
existing pilot admission, verified email and self-role security. Remember the
request only for the returned UID; no access is granted by the form itself.
Consent linking remains a separate slice.

### Phase 6D — optional account connection (candidate, #54)

Link an existing unregistered coaching subject by an explicitly accepted,
expiring one-use code; retain its identity and recorded history. Client
reads are server-only, trainer retains scoped logging while authorized,
and personal account stores remain isolated. Pilot admission and link
capability remain administrator-controlled. Revocation and synthetic
multi-account tests precede integration and separately approved rollout.

### Historical workout notes import (#59, foundation candidate)

Owner requested paste-to-CSV import for personal and coaching-client
workspaces, with new exercise creation. The first candidate adds the
local parser, CSV preview data and bounded atomic plan; UI and persistent
owner-scoped custom catalog are subsequent slices before release.
See [import design](WORKOUT_IMPORT.md).

#### Historical import UI and custom catalog (#59, dependent candidate)

The History import dialog, immutable actor-private catalog and local-first
confirmation are proposed on the foundation. The customExercises rules
capability is default off; display/analytics for shared custom records
reconstruct from authorized workout metadata. Independent review, scoped
tests, and separate owner-approved release/rules rollout are required.
The initial review identified three blockers; the focused correction adds
cross-runtime canonical identities, scoped snapshot CAS and immediate cached
catalog admission withdrawal. Focused re-review is required before merge.

### Coaching workspace clarity (#60, candidate)

Give the active client a separate label and prominent full-name heading in
the shared workspace banner. Keep existing access and return controls.
No data, schema, or rollout change.

## Phase 7 — Web and training programs (reviewed, merge approved)

Baseline: integrated +16 (PR #64, main `dd1ff784`) includes private workout
notes import, custom catalog and clearer coaching workspace. The owner
reports historical import success; repeat import is not a pending task.
Synthetic Android emulator → Chrome → Android recovery passed in CI #19.
Physical handset acceptance and a verified independent signing backup remain pending.

- [#65](https://github.com/matijaburic/gymlog/issues/65): prepare static
  Hosting on existing Spark project and synthetic cross-platform acceptance;
  [runbook](WEB_HOSTING.md). Production publication, signing recovery gate and
  physical Android/Web round trip require concrete confirmation. No hosting or
  Firebase rule rollout authorized by this preparation.
- [#66](https://github.com/matijaburic/gymlog/issues/66): reusable personal /
  trainer-owned templates, distinct planned values and safe start.
- [#67](https://github.com/matijaburic/gymlog/issues/67): immutable program/day
  snapshots assigned to coaching clients, planned versus actual completion;
  linked client access design only; future logging needs security review.

Separate focused PRs and independent reviews. No merge, rules deployment,
new APK or hosting deployment without explicit owner approval.

## Phase 7B1 — reusable templates (#66, reviewed)

Owner reports successful historical import on merged +16 (#64); no repeat
import. The implementation adds local actor-scoped reusable planned templates,
copy from completed workouts and atomic start of blank actual measurements.
Immutable plan snapshot is separate from results and existing cloud schema.
Personal/trainer library remains local-only until secure sync is independently
reviewed; preserve full existing workout and health recovery. Multi-day
coaching assignments and linked access design are a dependent separate PR
(#67). Web Hosting (#65) is independent. The owner approved merge and private +17 builds; rule changes and
Hosting publication remain separately gated.

## Phase 7B2 — multi-day program assignments (#67, reviewed)

Trainer can create a multi-day reusable program, edit and reorder days, assign
an immutable copy to a selected authorized coaching client and start one day
using the existing blank-actual compact editor. Completion is derived from
matching actual history; planned and actual results stay separate.
Templates/programs/assignments explicitly local-only; future cloud / linked
client reads and independently logged client workout ownership are planned in
[the design](WORKOUT_PROGRAMS.md). No new wire/schema/rule rollout. Owner approved private +17 artifacts;
Hosting publication remains separately gated.

### Phase 7 release verification follow-up

The configured Web +17 build passed. The first signed Android build exposed
a generated registrant reference to the debug-only integration plugin.
Separate test-only dependency resolution before retrying Android release
validation. Hosting, rules and production data remain unchanged.

### Android Back navigation (#74, merged)

PR #75 (main 3e8827fa) preserves Android in-app destination history without
retaining previous editor widgets. Web history and existing local/cloud data
are unchanged. Signed APK 0.3.0+18 was delivered after 203 Flutter tests and
release checks passed; physical handset verification is pending. Web 0.3.0+17
remains published on the existing Hosting site; verified version.json and
HTTPS headers on 2027-01-01. No Hosting publication of +18 was performed.

## Phase 8 — complete trainer/client workflow (in development)

Owner-approved scope: correct #73, verify +18 Android Back and existing Spark
Web/recovery acceptance, sync reusable templates/programs and immutable
assignments, then implement linked-client execution and trainer feedback.
Separate focused PRs: #73 UX, #65/#74 acceptance, #76 cloud plans,
#77 linked-client design/execution and #78 feedback, with independent reviews.
No merge, next APK, production rules or Hosting publish without final owner
approval; no billing. No changes
to imported history or active drafts. Physical Android acceptance and separate
signing-key backup are not yet verified.

### #73 UX correction (candidate)

Make the template library available during a draft, disable starting another
workout until the current one is finished or discarded, and clear the active
slot alone with revision/ID CAS. Nonempty drafts require confirmation. Create
program days directly through the planned measurement editor without creating a
separate reusable template. Preserve unsaved program name/days across editor
navigation, keep save visible at the bottom, and disable invalid save.

### Phase 8B — cloud plan synchronization (#76, candidate)

Adds actor/subject-bound plan synchronization on existing local stores with
separate durable CAS baselines, server-only cloud reads and transactional
revision writes. New default-off gate, separate collections, immutable
assignment snapshots and explicit conflict/pending state. Completion follows
actual synchronized workout records. Old app/local-only records are not
deleted or migrated destructively; unknown cloud data is rejected. Emulator
rules and unit tests required, plus the synthetic debug-only Android/Web
round trip. No linked-client reads/writes before #77 design review. No
production rollout or release before owner approval.

Independent review correction: persist an exact-scope denial barrier and
route authoritative account/subject failures to existing activation retirement.
Verify denial, offline retry, provider recreation, account/subject switch,
server reauthorization and separate ordinary rollout-disable behavior.

### Phase 8C — linked execution authorization foundation (#77, draft)

The independently reviewed design specifies reciprocal immutable day bindings,
separate exact client consent, dual rollout gates and compatible-reader
rollout. The first implementation slice adds the Rules and synthetic emulator
matrix for consent, revocation, unique atomic pairs and read isolation;
client workout writes remain denied. Next: typed source/UI, canonical v6
actual completion and mixed-version recovery, then trainer feedback (#78).

The draft authorization slice also adds the typed source, trainer publication
of existing assigned-day IDs, and a client consent/read-only plan view in
Profile. Server-only verification and account-switch visibility checks are
required before moving to v6 actual measurement entry.

### Phase 8C — linked client actual execution (#77B, candidate)

A separate actor-local draft/queue, explicit current assignment and consent,
blank actual inputs, immutable attributed v6 completion, idempotent canonical
creation, pending/conflict recovery and mixed-version trainer reconciliation.
The write capability is separate from the plan-read capability and defaults
off. Exact +18 compatibility and upgraded reader validation are required;
do not enable writing until both linked parties have compatible readers.
Trainer feedback (#78) is next; no release or production change is included.

#77B focused review correction: immutable v6 must match a verified, private
actor-owned validation root before claiming its reserved ID. Local write
drains survive linked editor retirement and block same-scope reopen until
accepted inputs are safely written; explicit actor-only retry is available.
The targeted synthetic browser acceptance includes the exact +18 linked
reader's mixed paginated history. Production flags remain off.

### Phase 8D — trainer feedback (#78 candidate)

Create and revise one general comment and individual exercise comments
against canonical completed client workouts without modifying actual
measurements, assigned snapshots or personal history. Explicit
trainerFeedback rollout capability, exact trainer/subject/workout/exercise
scope, optimistic revision CAS and server-only read for linked clients
(including retained history after revocation). Trainer can leave feedback
for an unregistered client; linking the exact subject exposes its own
comments. Offline workout logging remains available; feedback delivery
requires server confirmation and keeps unsaved editor input on transient
failure. Explicit access denial hides prior feedback and requires fresh
authorization before another save. Web CAS conflicts retain their typed
result across the transaction bridge. Tested separately from ETK and production.

### Phase 8 follow-up — personal workout sharing (#84, shipped +20)

Personal workout completion offers an explicit trainer sharing choice; History
supports selecting existing sessions in bulk and withdrawing sharing. Trainer
History/Progress use authorized read-only references, not additional actual
workout copies. See [design and rollout](PERSONAL_WORKOUT_SHARING.md). Native,
Rules, real browser acceptance and independent review passed. PR #85 merged,
Rules and Web +20 verified, signed APK +20 delivered. No real workout was
modified; physical linked-trainer acceptance remains pending.

### Active workout checkmarks (#86, candidate)

Per-set and whole-exercise completion marks in the active personal, coaching
and linked assigned workout editor. Keep the compact layout, reversible progress,
local recovery, existing finish/save semantics and all completed records. No
Firebase schema or Rules change; native and responsive UI regressions required
before owner-approved merge and release.
