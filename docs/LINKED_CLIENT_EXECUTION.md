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
asserting an assignment or workout ID inside JSON. Use two mutually bound create-only typed documents scoped under the same
coaching subject. A nested `programAssignments/{assignmentId}/days/{dayId}`
contains schemaVersion, trainerUid, clientId, assignmentId, dayId, workoutId,
serverCreatedAt; `assignedDayGrants/{reservedWorkoutId}` contains the same
identity tuple. Neither may be updated/deleted. The nested path guarantees
one binding per exact assignment/day, and the reverse path guarantees one
binding per reserved workout ID. Both must be created atomically by the
authorized trainer: validate exact immutable assignment existence and matching
owner/subject, document path identities and exact field schema, and require
matching `getAfter()` of the reciprocal document. Never authorize a different
binding from a pre-existing pair; identical retry is a read of both exact
committed documents, not a second create. Rules must check both paths for
client workout creation, current relationship and consent; the actual
workout ID must equal the bound ID. Thus grants cannot alias a day to two
IDs or reuse an ID for a different day. Opaque JSON is never an authority
source. The trainer is authorized to choose the plan/days but not to
fabricate another user's identity. The upgraded app additionally verifies
both identity tuples against the immutable decoded assignment snapshot.

Use one atomic pair per day; bounded batches may group complete pairs only
within measured Rules access/call limits. A day without both confirmed
reciprocal documents is not startable. Existing #76 assignment snapshots
remain unchanged; backfill missing pairs from the exact selected saved
snapshot under explicit trainer action, preserving the original reserved ID.
If a mismatched existing binding or actual history is found, fail closed,
retain the original data and surface the conflict; never generate another ID.
Deny a grant if its referenced assignment is absent. Client access only to
assignments for their current linked subject, with server read verification.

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

## Compatible rollout and canonical recovery

Do not enable client v6 creation until the paired trainer/client upgraded
readers are distributed and the operator explicitly verifies compatible
rollout for affected linked participants; require a separate default-off
server capability for v6 execution and block incompatible clients from new
execution. A capability is not proof every old installed device was upgraded;
if this cannot be established for the pilot, leave client creation disabled.
Older +18 readers reject v6, skip it in linked history, and may retain a
competing local payload with `remote-invalid` while excluding that row from
assignment completion. Disabling creation after a v6 result exists cannot
make it readable on +18. Document that old versions cannot show all linked
history or correct attribution; require upgrade rather than promise that
legacy readers understand new results.

The upgraded reconciliation path must treat a valid server-confirmed
canonical client result as the winner for its reserved ID, even when a
trainer device has an offline pending/edit/rejected/conflicting local result.
In a single local transaction, preserve the losing payload with original
identity and provenance in a separate account/subject-scoped quarantine or
recovery namespace (or equivalent atomically durable separate record), and
replace the visible canonical record with the confirmed server winner. The
quarantined record is never an ordinary workout, cannot contribute to
completion or analytics, and is never automatically uploaded, edited or
resurrected as the same reserved ID. On failure to preserve the losing bytes,
retain both states safely and do not claim confirmed completion. A resumed
acknowledgment is idempotent and includes the winner identity. Upgraded readers
show exactly one actual workout, one completion and correct immutable actor
attribution; no destructive retry, editing or deletion of the winning row.
No silent fallback to the legacy local result.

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
  two different IDs for one day, reuse of one reserved ID for another day,
  partial/nonreciprocal pair, non-atomic publication, preservation of old IDs,
  denied extra fields, mismatched author, duplicate identical and divergent
  concurrent completion, legacy trainer/client races and tombstone,
  account switches and no arbitrary client reads/writes. Test all existing
  rules unchanged.
- Mixed-version regression: two valid legacy workouts surrounding a v6 client
  result across a pagination boundary, plus a competing pending trainer row
  with the same reserved ID. Exercise exact +18 trainer and linked-history
  readers and upgraded readers; prove unaffected history is retained, no
  destructive retry/delete, and one upgraded completion/actor with durable
  quarantine of the losing payload. Gate activation until compatible rollout.
- Flutter tests: linked client assignment selection, independent draft,
  actual fractional reps/cardio, previous results, plan/actual distinction,
  source labels, retry and offline restart, pending/confirmed/conflict,
  denied account or subject switch, immutable plan and no personal history
  writes. Actual Android↔Web demo acceptance with synthetic identities, no
  production test writes. Bound timeouts, pagination, reads and writes.
- On review PASS build focused PR, exact head tests and independent code
  review. Final separate owner approval for merge, Firebase Rules/indexes,
  gating, Hosting and APK.

## Phase 8C actual execution candidate (#77B)

The linked editor uses the ordinary compact measurement fields and a distinct
actor-scoped draft/queue. Planned measurements and previous results appear
only as references following fresh server authorization; actual fields start
empty. A previously started draft can be reopened locally from Profile while
offline, with sync retried only after the current relationship is verified.
Completed client results carry immutable actor, assignment and day identity.
The v6 outer envelope contains the fully validated legacy actual (schemas
1–3), not planned data or an edit overlay. Both linkedExecution and the
separate linkedWorkoutWrite capabilities must be enabled for both parties.
They remain disabled in production. Existing results keep their prior wire
schema. A trainer's competing payload is retained atomically in the
subject-local recovery namespace, not counted as another completed workout.
Neither a tombstone nor an occupied canonical ID is overwritten.

The synthetic legacy regression ran against the exact APK +18 source
commit 3e8827fa9bcf45b67c5cc992775ad5aa734e144b. The old decoder rejects
the v6 envelope, and a 52-row mixed paginated history (51 supported legacy
rows plus v6) preserves the old competing pending payload as remote-invalid
without upload or deletion; the result is excluded from assignment history.
The test-only fixture is in scripts/compatibility/legacy_v6_acceptance_test.dart.txt;
copy it into test/legacy_v6_acceptance_test.dart of that detached old checkout
and run Flutter 3.50.4 with locked dependencies. This verifies old-reader
behavior, not compatibility of an old client with live v6 creation; the
upgraded reader is a rollout prerequisite.

The opt-in linked Firebase browser acceptance uses only demo-gymlog Auth and
Firestore emulators and fresh synthetic users. The existing Web workflow
has a targeted phase8_linked_acceptance option (no production deployment,
APK, or release bundle). The local attempt started both emulators and seeded
synthetic users, but Chromium's launcher had no installed browser binary;
it could not execute the browser test. The browser test is therefore pending
a supported runner, not a local PASS.

### Targeted review corrections (P82-01 / P82-02)

A client-authored v6 upload no longer accepts a merely well-shaped outer
envelope. Before the canonical create transaction, the adapter materializes
temporary private validation nodes under the authenticated actor's
`users/{uid}/linkedProofWorkouts/{workoutId}/linkedProofs/{proofId}`.
Each immutable leaf validates one complete measured set (including type,
range, valid optional advanced keys and nonblank measurement); an exercise
node proves its exact set list, and bounded binary joins verify the exact
concatenation, unique exercise/set IDs, canonical measurement version flags
and conservative encoded size budget. Firestore Rules cannot iterate all
250 sets in one expression, so the canonical transaction checks equality
with a verified root and independently rechecks the exact trainer/client
consent and reciprocal reserved day binding. A proof grants no coaching
permissions and is never a history row. Valid v6 results remain immutable;
malformed, incomplete or forged proofs cannot reserve the canonical ID.
The proof namespace is actor-private (no trainer/other-account reads or writes; the actor can
list temporary nodes only for bounded cleanup). Derived nodes are best-effort
deleted after the transaction, including conflicts. Interrupted copies are
swept on a subsequent retry once the canonical record exists. An interrupted
unfinished attempt uses fresh proof IDs, and the canonical workout ID stays
free; no automatic deletion of workouts.
There is a bounded temporary document/write overhead, not a new paid service.
No v6 writer is currently deployed. The persisted v6 envelope now includes
the server-validation receipt ID; legacy v1–5 remain unchanged. Exact
integral numeric representation differences in Firestore are normalized
only for the v6 reader, without rounding fractional measurements.

The linked editor now uses an actor/environment/project/relationship-keyed
local-write lease retained independently of its route/controller provider.
When an account changes or the dialog closes, the old controller's accepted
local snapshots drain before the same scope can be reopened. A failed
storage write retains the old exact CAS base and accepted inputs; only the
matching active account can retry from Profile. Other accounts see no
draft data or retry. This does not authorize remote work or alter personal
or coach-owned histories. Tests hold a write, accept fractional inputs,
switch A→B→A, fail the write, verify the barrier, and retry.

A second real Chrome test runs the exact APK +18 source against the same
synthetic emulator session containing 50 newer v1–3 records, one v6 record
and one older v1–3 record; it checks both pages, one unreadable v6 result,
and no personal import. This remains a rollout condition until CI passes.

## Phase 8D trainer feedback (#78 candidate)

Feedback is a separate revisioned document under the exact coaching
subject's completed workout, not an edit to the workout or plan. The
stable target is "workout" or an exercise ID encoded as unpadded base64url,
so arbitrary existing Unicode/custom IDs cannot select another route.
The server verifies the target against the *current* actual exercise IDs
(legacy v1–3, edited v5 current, or immutable v6 actual) and rejects
tombstones. The trainer's authenticated UID is the author. A new
default-off `trainerFeedback` capability gates trainer writes and
client reads. The linked client can read only the exact existing shared
history, including historical feedback after revocation under the
established read-only contract; no new trainer writes after revocation,
and no client writes. Unlinked trainer-owned client workspaces may receive
feedback that becomes visible only if that specific client later links.

A general comment and individual exercise comments can be saved or
revised independently. Each update uses revision CAS, immutable identity
and server-created/updated timestamps. The same desired text is idempotent
after lost acknowledgement; a divergent stale revision is rejected, not
silently overwritten. Clearing a comment creates an empty new revision
without deleting training history. The trainer editor and client view load
fresh data on demand, so opening the general history adds no feedback
reads for collapsed workouts. Existing local training and offline recovery
are unchanged. Feedback itself requires a confirmed connection and
relationship; own unsaved input is retained in the active dialog after a
transient network failure or revision conflict, but foreign feedback is
never cached for offline display. Account/background retirement hides
private values immediately. No production rollout or billing is included.
