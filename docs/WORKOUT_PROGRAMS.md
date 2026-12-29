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
