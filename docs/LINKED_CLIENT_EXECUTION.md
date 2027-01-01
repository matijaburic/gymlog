# Phase 8C — linked-client execution design (review required)

Issue #77. Depends on #76's separately reviewed plan sync and immutable
assignment snapshots. This document proposes, but does not implement, new
permissions. No client-side write rule should change until independent design
review is complete. No production changes, billing, release or imported data
modification.

## Ownership and explicit authorization

Existing subject identity remains (trainerUid, roster clientId); the linked
client authenticates as their own UID, never as the trainer. Use the existing
consent link and exact immutable invitation ID. The original link granted
read-only history, so a separate in-app client opt-in is required before
logging to this shared space. Bind the opt-in to verified client UID,
trainer UID, client ID and current invite ID; create/revoke only by that
verified client. No access inferred from name/email, no access to the
trainer's private reusable plan library or unrelated personal workouts.

New `linkedExecution` capabilities (default-off) required for both trainer and
client, in addition to admitted verified email, the existing trainer role,
active nonarchived roster, current linked ACL and existing link capability.
For client writes the ACL must be **linked**, not revoked. Preserve existing
historical client-read contract on revocation; no new assignments, feedback
or writes after revocation, trainer access ceases as under current Rules.
No trainer impersonation, automatic ownership transfer or merging personal
history into coaching history. Client's own account and unrelated clients
remain separate.

## Assignment day authorization and single canonical completion

The v1 assignment snapshot is intentionally opaque bounded JSON, not an
authorization document. A client cannot obtain write permission merely by
asserting an assignment or workout ID inside JSON. Add a separate create-only
typed `assignedDayGrants/{reservedWorkoutId}` under the exact coaching
subject, populated only by authorized trainer for an existing immutable
assignment. Envelope: schemaVersion, trainerUid, clientId, assignmentId,
dayId, workoutId, serverCreatedAt. Validate the existing assignment envelope
and same owner/scope in Rules; no grants may target another UID/subject,
and the exact linked client cannot create or edit grants. Client verifies
grant identity against the decoded immutable assignment; opaque plan content
itself never confers authority. Document the trust boundary: the trainer is
authorized to choose the plan/days, not to fabricate another user's identity.
Use explicit per-day grants, idempotent create, no replacement of reserved IDs.
Multiple days use bounded batches; incomplete grant publication must not make
a day startable. Existing #76 assigned snapshots remain unchanged; backfill
missing grants from the exact selected saved snapshot under explicit trainer
action, never regenerate the original reserved ID. Deny a grant if its
referenced assignment is absent. Client access only to assignments for their
current linked subject, with server read verification.

**Use existing canonical `coachingSubjects/{clientId}/workouts/{workoutId}`
for both trainer and client.** Two distinct actual-result collections would
allow duplicate completions during offline races. A trainer's existing
wire v1–5 remains valid; the client may create a new append-only versioned
envelope (proposed v6) at the same reserved ID only. Include immutable
trainer-ownerUid, recordedByUid (actual authenticated client), recordedByRole,
assignmentId, dayId and explicit actual measurements. Use existing validated
actual workout content and completedAtMs, preserve fractional/advanced
measurements and timestamps. Rules validate actor, exact grant, current link
and consent and existing measurement gates for trainer/actor. A transaction
reads exact ID first, accepts only byte/semantic-equivalent retry from the
same actor, otherwise records a conflict (not an overwrite). A simultaneous
trainer legacy write also uses that same document ID: at most one create can
succeed. Existing trainer deletion tombstones reserve the ID and must never
be overwritten. Legacy writes/edits cannot edit the new client envelope.
New readers decode both old and new envelopes; unknown versions fail closed.
Do not let generic personal/workout upload encode a client result as a legacy
trainer record. Explicitly label the source in trainer and client
history (Croatian: 'Upisao trener' / 'Upisao klijent'); historical trainer
records retain their existing semantics. Do not claim author identity for
data whose source is actually unknown. Editing/deletion of a new client
record is denied until a distinct reviewed correction contract; trainer may
provide feedback or adjust the future plan instead.

## Local state, offline and revocation

Separate local namespace keyed by exact environment, Firebase project,
client UID, trainer UID, client ID and invite ID, distinct from personal
workouts and trainer's coaching namespace. Use original compact draft model
and local transactional CAS; actual values empty until user enters/confirms,
plan and previous actual results are reference only. Expose one local draft
per selected linked subject; store selected day grant identity with the
draft. Accept offline edits only to an already server-authorized started
draft; do not unlock new assignments from old cached ACL. Keep accepted
client-entered actual draft durable through restart/account switch, but do
not reveal other actors' histories from cache when authorization cannot be
refreshed. On completion locally queue immutable pending actual content;
require server confirmation before showing synced completion, and preserve
the exact payload and conflict state if access/revision/identity is denied.
After revoke, never send new writes; retain the local client's own accepted
work for explicit recovery and do not display a trainer's stale private plan
to another account. Current linked clients retain the preexisting server-only
historical read policy, not new assignment execution.

The trainer reads canonical actual history, and completion is derived by
matching reserved ID to non-conflicting completed result rather than
writing a separate counter. Compare planned measurements from immutable
assignment snapshot with actual measurements. No app-generated zeroes or
silent planned-to-actual copy. Existing client body measurements and
personal health remain independent.

## Feedback (next slice #78)

Under exact subject/workout use a bounded, versioned trainer-authored
feedback record with workout-level and exercise-ID-specific comments,
timestamp and revision CAS, visible only to the intended linked account
per current relationship/read contract. Refer to an actual completed
workout and recorded exercise identity; never edit a historical workout
or assigned snapshot to store feedback. New writes stop on revocation.
Future changes create new assignment snapshots; archived or completed
assignments do not change retroactively.

## Required independent review and verification

- Review whether explicit current link/consent + typed grant is enough with
  Spark Rules, including document access call and expression budgets.
  Fail closed if server Rules cannot enforce exact identity/role/subject and
  single canonical completion; do not introduce a billed service as workaround.
- Review schema compatibility, legacy readers, edit/deletion tombstones,
  immutable attribution and no cross-actor role/owner alias. Ensure no
  double completion across old trainer and new client builds.
- Rules emulator: unauthorized/mismatched owner/role/UID, unverified,
  unadmitted, disabled capability, archived/revoked/old or replayed invite,
  absent/wrong grant, wrong subject, wrong assignment/day/workout ID,
  denied extra fields, mismatched author, duplicate identical and divergent
  concurrent completion, legacy trainer/client races and tombstone,
  account switches and no arbitrary client reads/writes. Test all existing
  rules unchanged.
- Flutter tests: linked client assignment selection, independent draft,
  actual fractional reps/cardio, previous results, plan/actual distinction,
  source labels, retry and offline restart, pending/confirmed/conflict,
  denied account or subject switch, immutable plan and no personal history
  writes. Actual Android↔Web demo acceptance with synthetic identities, no
  production test writes. Bound timeouts, pagination, reads and writes.
- On review PASS build focused PR, exact head tests and independent code
  review. Final separate owner approval for merge, Firebase Rules/indexes,
  gating, Hosting and APK.
