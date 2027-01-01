# Workout programs and secure linked access proposal

Phase 7B1 (#66) and Phase 7B2 (#67) are separate review candidates on the
merged +16 baseline; neither is merged or published. Reusable templates and
programs are device-local in this first implementation. Their local stores
reuse the existing transactional scoped storage infrastructure with independent
versioned prefixes. Offline local personal templates remain available under
the existing authorized account activation. Coaching access remains subject
to the same active verified workspace/revocation barrier as actual workouts;
no new offline admission is created. The UI explicitly identifies local-only
plans and does not promise another-device recovery of them.

## Plans and snapshots

A `WorkoutTemplate` is a plan, never `WorkoutSession`. It reuses measurement
value objects for ordered per-set targets, preserves missing values and
fractional repetitions, and excludes measured HR/energy on historical copy.
The ordinary compact actual editor starts atomically with blank actual
measurements and a separate immutable planned snapshot. Actual completion
requires deliberately entered valid actual results. An archived or unavailable
exercise cannot be started from a template through the controller.

Trainer-owned `TrainingProgram` contains ordered, named day plans. The trainer
can create/edit the program in their own Profile or in an authorized client
workspace. A day copies the selected template, not a mutable reference. An
assignment serializes a complete immutable program snapshot for a specific
trainer UID and client roster ID. The owner library is actor-scoped; each
client assignment store has an independently encoded actor+client scope.
Assign from the selected client, not from an unverified identifier. An exact
saved program is required; edits never mutate the assignment.

Each day reserves an opaque unique workout ID at assignment time. Starting the
day is captured by the exact currently authorized coaching workout controller,
checks existing history including deletion markers, and uses the existing
native/IndexedDB atomic draft CAS. The actual history remains unchanged except
for a deliberate normal completed workout. Completion is derived by matching
that ID against the selected client's non-conflicting completed history; it
is not marked by merely starting or viewing the plan. Deleted records do not
count as completed and cannot be resurrected with the same reserved ID. Actual
and planned results are separately labeled; archived templates/program edits
cannot retroactively modify either saved history or assigned plan targets.

## Future cloud and linked-device access (design only)

Before enabling synchronization, independently review a bounded versioned
schema and wire compatibility, transactional idempotent and conflict-safe local
outbox/recovery, separately gated actor-owned template and program stores, and
immutable client-subject assignments. Never place plans in the existing
workout or health wire schemas. A proposed path under the existing verified
trainer profile and coaching-subject authority should use opaque IDs, a strict
size/set/day/version bound, immutable assignment content, and enforce the
same currently confirmed coach/admission/subject state for trainer writes.
Only explicit account linking through the existing expiring, single-use
invitation and matching linked UID can grant linked client read access;
server-only reads, no guessing by email, no contact disclosure, no access
from the trainer's personal history, and immediate revocation. No ability
for a linked account to edit trainer templates, assignments or another
client's history. A linked account's existing local personal history is
independent; recovery must preserve both sets. Permit no writes by linked
clients until ownership, conflict handling, attribution, idempotency,
consent/revocation, draft and completion synchronization are separately
reviewed and approved. Default deny unknown schema/role/capability.

No cloud path or capability is implemented/enabled in this candidate; the
current Firestore rules remain unchanged. The future proposal requires a
separate security review, synthetic multi-account emulator tests, and an
owner-approved rollout. No real workout data is used in testing.

## Phase 8B candidate — cloud plan synchronization (#76)

This slice adds three separate owner-scoped collections on the existing Spark
project, gated by existing admission plus default-off `syncAccess.planSync`:

- `users/{uid}/workoutTemplates/{id}`: personal/trainer's private template library.
- `trainerProfiles/{uid}/trainingPrograms/{id}`: trainer role required.
- `trainerProfiles/{uid}/coachingSubjects/{clientId}/programAssignments/{id}`:
  current coaching authorization required; immutable create-only snapshots.

Each v1 cloud envelope has exact schemaVersion, ownerUid, kind, id, revision,
payload and serverUpdatedAt fields. The payload is bounded canonical JSON
(max 180,000 UTF-8 bytes enforced by clients; length bound in Rules). Rules
verify exact identity/collection, revision increment, server timestamp and
current admission/role/subject; they never derive privileges from opaque
JSON. Model decoding and canonical re-encoding reject unknown, malformed or
lossy nested fields, noncanonical identifiers and out-of-scope assignments.
No new composite indexes: disable single-field indexing of private payloads
and paginate by document ID (50 rows, at most 1,000 per scope).

The existing v1 SQLite/IndexedDB template/program/assignment namespaces stay
intact. A separate local mirror per exact scope persists the last confirmed
cloud revision and canonical value. Local edits (including edits by older
local-only apps) stay in the original library. On opening the list, after a
local save, on deliberate retry and after successful workout reconnect while
the list is mounted, reconcile using three-way comparison: unchanged local
accepts confirmed server updates; unchanged server accepts exact local
change via transaction CAS; equal values acknowledge without rewriting;
divergent edits retain both copies and label a conflict. The remote version
is not deleted/replaced on ambiguity, and a missing/rolled-back remote record
is a conflict. Local CAS protects reconstruction; mirror CAS acknowledges
only exact submitted value. A crash, lost acknowledgement or offline edit
leaves durable local data recoverable, not an invented successful upload.
Network failures leave a pending status; authoritative access/session
denial never returns an offline success. Explicitly disabled capability
leaves the old local-only workflow. No automatic deletions or forced conflict
resolution; an existing conflict must remain visible until deliberately
resolved in a subsequent focused UX change.

Assignment snapshots are independent of later reusable edits. Completion
remains derived from matching **actual** non-conflicting workout history on
each restored device; pending local results are explicitly marked until the
existing workout sync confirms. No writable duplicated completion counter or
new workout wire schema. Linked-client plan reads and writes remain denied
until #77 ownership/security review. No real data, deployment, billing or
new release. An emulator-only Android → Chrome → Android test is extended
to write/refetch/revise plans, verify immutable assignments, derive actual day
completion and check account/client isolation; its execution is a separate
debug acceptance gate, not a signed APK or new release.
